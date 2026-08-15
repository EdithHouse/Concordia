-- migrations/001_init.sql
-- Inicial: extensiones, tablas, triggers, RLS, RPCs
-- Requiere: role con permisos para crear extensions y crear triggers (ejecute con Supabase SQL Editor)

-- 0) EXTENSIONES (PostGIS para cálculo de distancias)
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS postgis;

-- 1) Tabla profiles (vinculada a auth.users.id)
CREATE TABLE IF NOT EXISTS public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users ON DELETE CASCADE,
  full_name text,
  email text,
  phone text,
  avatar_url text,
  role text DEFAULT 'passenger' CHECK (role IN ('passenger','driver')),
  rating numeric(3,2) DEFAULT 5.00,
  total_rides integer DEFAULT 0,
  balance numeric(12,2) DEFAULT 0,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_profiles_email ON public.profiles(email);

-- 2) driver_profiles (info específica del conductor)
CREATE TABLE IF NOT EXISTS public.driver_profiles (
  user_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  status text DEFAULT 'offline' CHECK (status IN ('offline','online','busy','suspended')),
  available boolean DEFAULT false,
  verified boolean DEFAULT false,
  total_trips integer DEFAULT 0,
  total_earnings numeric(12,2) DEFAULT 0,
  current_location geography(Point,4326),
  last_location_update timestamptz,
  updated_at timestamptz DEFAULT now()
);

-- 3) vehicles
CREATE TABLE IF NOT EXISTS public.vehicles (
  id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
  driver_id uuid REFERENCES public.profiles(id) ON DELETE CASCADE,
  brand text, model text, year integer, color text, plate text,
  vehicle_type text, capacity integer, photo_url text,
  verified boolean DEFAULT false,
  created_at timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_vehicles_driver ON public.vehicles(driver_id);

-- 4) trips (viajes) - tabla principal
CREATE TABLE IF NOT EXISTS public.trips (
  id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
  passenger_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  driver_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  status text NOT NULL DEFAULT 'searching' CHECK (status IN ('searching','accepted','driver_arriving','driver_arrived','in_progress','completed','cancelled')),
  mode text DEFAULT 'ride', -- ride | delivery | freight | intercity
  origin_text text,
  origin_lat double precision,
  origin_lng double precision,
  destination_text text,
  destination_lat double precision,
  destination_lng double precision,
  estimated_distance_m integer,
  estimated_duration_s integer,
  estimated_fare numeric(12,2),
  final_fare numeric(12,2),
  passenger_rating integer,
  driver_rating integer,
  requested_at timestamptz DEFAULT now(),
  accepted_at timestamptz,
  started_at timestamptz,
  completed_at timestamptz,
  cancelled_at timestamptz,
  cancellation_reason text,
  metadata jsonb DEFAULT '{}'
);
CREATE INDEX IF NOT EXISTS idx_trips_status ON public.trips(status);
CREATE INDEX IF NOT EXISTS idx_trips_passenger ON public.trips(passenger_id);
CREATE INDEX IF NOT EXISTS idx_trips_driver ON public.trips(driver_id);

-- 5) driver_locations (historia liviana; insert/update kinda upsert)
CREATE TABLE IF NOT EXISTS public.driver_locations (
  driver_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  latitude double precision,
  longitude double precision,
  heading double precision,
  speed double precision,
  accuracy double precision,
  updated_at timestamptz DEFAULT now()
);

-- 6) payments
CREATE TABLE IF NOT EXISTS public.payments (
  id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
  trip_id uuid REFERENCES public.trips(id) ON DELETE SET NULL,
  passenger_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  driver_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  amount numeric(12,2),
  currency text DEFAULT 'USD',
  status text DEFAULT 'pending' CHECK (status IN ('pending','succeeded','failed','refunded')),
  payment_method text,
  transaction_reference text,
  created_at timestamptz DEFAULT now()
);

-- 7) wallets & transactions
CREATE TABLE IF NOT EXISTS public.wallets (
  user_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  balance numeric(12,2) DEFAULT 0,
  updated_at timestamptz DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.transactions (
  id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
  wallet_id uuid REFERENCES public.wallets(user_id) ON DELETE CASCADE,
  amount numeric(12,2),
  kind text CHECK(kind IN ('credit','debit')),
  description text,
  created_at timestamptz DEFAULT now()
);

-- 8) ratings
CREATE TABLE IF NOT EXISTS public.ratings (
  id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
  trip_id uuid REFERENCES public.trips(id) ON DELETE CASCADE,
  rater_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  rated_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  score integer CHECK(score>=1 AND score<=5),
  comment text,
  created_at timestamptz DEFAULT now()
);

-- 9) notifications
CREATE TABLE IF NOT EXISTS public.notifications (
  id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id uuid REFERENCES public.profiles(id) ON DELETE CASCADE,
  title text,
  body text,
  metadata jsonb DEFAULT '{}',
  read boolean DEFAULT false,
  created_at timestamptz DEFAULT now()
);

-- 10) emergency_contacts
CREATE TABLE IF NOT EXISTS public.emergency_contacts (
  id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id uuid REFERENCES public.profiles(id) ON DELETE CASCADE,
  name text,
  phone text,
  created_at timestamptz DEFAULT now()
);

-- 11) support_tickets
CREATE TABLE IF NOT EXISTS public.support_tickets (
  id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  subject text,
  body text,
  status text DEFAULT 'open' CHECK (status IN ('open','in_progress','resolved','closed')),
  created_at timestamptz DEFAULT now()
);

-- 12) trigger: create profile automatically when auth.users row is inserted
-- This uses the standard pattern: function + trigger on auth.users (needs to be executed by the DB owner)
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO public.profiles (id, email, full_name, created_at, updated_at)
    VALUES (NEW.id, NEW.email, COALESCE(NEW.user_metadata->>'full_name', NEW.email), now(), now())
    ON CONFLICT (id) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;

-- Attach trigger to auth.users (Supabase exposes auth.users in schema auth)
DROP TRIGGER IF EXISTS trg_auth_user_created ON auth.users;
CREATE TRIGGER trg_auth_user_created
AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE PROCEDURE public.handle_new_user();

-- 13) fares: function fare_calc uses PostGIS to compute great-circle distance and a fare estimate
CREATE OR REPLACE FUNCTION public.fare_calc(origin_lat double precision, origin_lng double precision, dest_lat double precision, dest_lng double precision, vehicle_type text DEFAULT 'economy')
RETURNS numeric LANGUAGE plpgsql AS $$
DECLARE
  dist_m double precision;
  dist_km numeric;
  base numeric := 1.50; -- tarifa base
  per_km numeric := 0.90; -- por km
  per_min numeric := 0.15; -- por minuto (estimado, se puede mejorar)
  est_min integer := 10;
  factor_vehicle numeric := 1;
BEGIN
  IF vehicle_type = 'comfort' THEN factor_vehicle := 1.35; END IF;
  IF vehicle_type = 'van' THEN factor_vehicle := 1.8; END IF;
  dist_m := ST_DistanceSphere(ST_MakePoint(origin_lng, origin_lat), ST_MakePoint(dest_lng, dest_lat));
  dist_km := (dist_m/1000)::numeric;
  RETURN round((base + per_km * dist_km) * factor_vehicle, 2);
END;
$$;

-- 14) RPC: create_trip (inserta fila autorizada por auth.uid() y calcula tarifa en servidor)
CREATE OR REPLACE FUNCTION public.create_trip_rpc(
  p_origin_text text,
  p_origin_lat double precision,
  p_origin_lng double precision,
  p_destination_text text,
  p_dest_lat double precision,
  p_dest_lng double precision,
  p_mode text DEFAULT 'ride',
  p_vehicle_type text DEFAULT 'economy'
)
RETURNS TABLE(trip_id uuid) LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  user_id uuid := auth.uid();
  est_fare numeric;
  new_id uuid;
BEGIN
  IF user_id IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;

  est_fare := public.fare_calc(p_origin_lat, p_origin_lng, p_dest_lat, p_dest_lng, p_vehicle_type);
  INSERT INTO public.trips (
    passenger_id, status, mode, origin_text, origin_lat, origin_lng, destination_text, destination_lat, destination_lng,
    estimated_fare, requested_at
  ) VALUES (
    user_id, 'searching', p_mode, p_origin_text, p_origin_lat, p_origin_lng, p_destination_text, p_dest_lat, p_dest_lng, est_fare, now()
  ) RETURNING id INTO new_id;
  RETURN QUERY SELECT new_id;
END;
$$;

-- 15) RPC: accept_trip (control de carrera: intenta asignar si sigue en searching)
CREATE OR REPLACE FUNCTION public.accept_trip_rpc(p_trip_id uuid)
RETURNS TABLE(success boolean, message text) LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  driver uuid := auth.uid();
  locked boolean;
  updated_rows int;
BEGIN
  IF driver IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;

  -- prevención de race: lock por trip id (advisory lock)
  PERFORM pg_advisory_xact_lock(('x' || replace(p_trip_id::text,'-',''))::bit(64)::bigint);

  -- solo se puede aceptar si el viaje está en 'searching'
  UPDATE public.trips
  SET driver_id = driver,
      status = 'accepted',
      accepted_at = now()
  WHERE id = p_trip_id AND status = 'searching'
  RETURNING id INTO updated_rows;

  IF FOUND THEN
    RETURN QUERY SELECT true, 'accepted';
  ELSE
    RETURN QUERY SELECT false, 'already_assigned_or_not_searching';
  END IF;
END;
$$;

-- 16) RPC: set_driver_available (actualiza driver_profiles.available y status)
CREATE OR REPLACE FUNCTION public.set_driver_available_rpc(p_available boolean)
RETURNS TABLE(success boolean) LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  uid uuid := auth.uid();
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  UPDATE public.driver_profiles
    SET available = p_available, status = CASE WHEN p_available THEN 'online' ELSE 'offline' END, updated_at = now()
    WHERE user_id = uid;
  RETURN QUERY SELECT true;
END;
$$;

-- 17) RPC: start_trip_rpc, finish_trip_rpc
CREATE OR REPLACE FUNCTION public.start_trip_rpc(p_trip_id uuid)
RETURNS TABLE(success boolean) LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  uid uuid := auth.uid();
BEGIN
  UPDATE public.trips
  SET status = 'in_progress', started_at = now()
  WHERE id = p_trip_id AND driver_id = uid AND status IN ('accepted','driver_arriving','driver_arrived');
  IF FOUND THEN RETURN QUERY SELECT true; ELSE RETURN QUERY SELECT false; END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.finish_trip_rpc(p_trip_id uuid, p_final_fare numeric DEFAULT NULL)
RETURNS TABLE(success boolean) LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  uid uuid := auth.uid();
BEGIN
  UPDATE public.trips
  SET status = 'completed', completed_at = now(), final_fare = COALESCE(p_final_fare, final_fare)
  WHERE id = p_trip_id AND driver_id = uid AND status = 'in_progress';
  IF FOUND THEN
    -- actualizar estadísticas básicas
    UPDATE public.profiles SET total_rides = COALESCE(total_rides,0) + 1 WHERE id = (SELECT passenger_id FROM public.trips WHERE id = p_trip_id);
    UPDATE public.driver_profiles SET total_trips = COALESCE(total_trips,0) + 1 WHERE user_id = uid;
    RETURN QUERY SELECT true;
  ELSE
    RETURN QUERY SELECT false;
  END IF;
END;
$$;

-- 18) Habilitar RLS y policies (ejemplos importantes)
-- profiles: sólo el usuario puede seleccionar/actualizar su perfil
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
CREATE POLICY "profiles_select_own" ON public.profiles FOR SELECT USING (id = auth.uid());
CREATE POLICY "profiles_update_own" ON public.profiles FOR UPDATE USING (id = auth.uid());

-- driver_profiles
ALTER TABLE public.driver_profiles ENABLE ROW LEVEL SECURITY;
CREATE POLICY "driver_profiles_select_own" ON public.driver_profiles FOR SELECT USING (user_id = auth.uid());
CREATE POLICY "driver_profiles_update_own" ON public.driver_profiles FOR UPDATE USING (user_id = auth.uid());
-- Allow anyone to insert a driver_profile if they own it
CREATE POLICY "driver_profiles_insert_own" ON public.driver_profiles FOR INSERT WITH CHECK (user_id = auth.uid());

-- vehicles: owner can CRUD
ALTER TABLE public.vehicles ENABLE ROW LEVEL SECURITY;
CREATE POLICY "vehicles_select_owner" ON public.vehicles FOR SELECT USING (driver_id = auth.uid());
CREATE POLICY "vehicles_insert_owner" ON public.vehicles FOR INSERT WITH CHECK (driver_id = auth.uid());
CREATE POLICY "vehicles_update_owner" ON public.vehicles FOR UPDATE USING (driver_id = auth.uid());
CREATE POLICY "vehicles_delete_owner" ON public.vehicles FOR DELETE USING (driver_id = auth.uid());

-- trips: passengers see sus trips; drivers see trips where they are driver; public can insert (create_trip_rpc does server-side insert)
ALTER TABLE public.trips ENABLE ROW LEVEL SECURITY;
CREATE POLICY "trips_select_passenger" ON public.trips FOR SELECT USING (
  passenger_id = auth.uid() OR driver_id = auth.uid()
);
-- Prevent clients from directly inserting trips; use RPC that runs as security definer
CREATE POLICY "trips_insert_none" ON public.trips FOR INSERT USING (false);
CREATE POLICY "trips_update_passenger_or_driver" ON public.trips FOR UPDATE USING (passenger_id = auth.uid() OR driver_id = auth.uid());

-- driver_locations
ALTER TABLE public.driver_locations ENABLE ROW LEVEL SECURITY;
CREATE POLICY "driver_locations_update_own" ON public.driver_locations FOR UPDATE USING (driver_id = auth.uid());
CREATE POLICY "driver_locations_select_own" ON public.driver_locations FOR SELECT USING (driver_id = auth.uid() OR true); -- allow selection for mapping; you can refine by area

-- payments, wallets, transactions, ratings, notifications, ...: basic policies
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
CREATE POLICY "payments_select_owner" ON public.payments FOR SELECT USING (passenger_id = auth.uid() OR driver_id = auth.uid());
CREATE POLICY "payments_insert_rpc" ON public.payments FOR INSERT USING (false);

-- NOTA: revisar y endurecer políticas de lectura pública para driver_locations/trips según necesidad (ej. policy basada en bounding box)

-- 19) Triggers de actualización de updated_at
CREATE OR REPLACE FUNCTION public.update_timestamp()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

-- attach to profiles, driver_profiles, wallets
DROP TRIGGER IF EXISTS profiles_updated_at ON public.profiles;
CREATE TRIGGER profiles_updated_at BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE PROCEDURE public.update_timestamp();

DROP TRIGGER IF EXISTS driver_profiles_updated_at ON public.driver_profiles;
CREATE TRIGGER driver_profiles_updated_at BEFORE UPDATE ON public.driver_profiles FOR EACH ROW EXECUTE PROCEDURE public.update_timestamp();

DROP TRIGGER IF EXISTS wallets_updated_at ON public.wallets;
CREATE TRIGGER wallets_updated_at BEFORE UPDATE ON public.wallets FOR EACH ROW EXECUTE PROCEDURE public.update_timestamp();

-- 20) Concessión de permisos a autenticados para ejecutar RPCs y select en tablas donde se necesita
GRANT EXECUTE ON FUNCTION public.create_trip_rpc(text,double precision,double precision,text,double precision,double precision,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.accept_trip_rpc(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_driver_available_rpc(boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.start_trip_rpc(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.finish_trip_rpc(uuid, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fare_calc(double precision,double precision,double precision,double precision,text) TO authenticated;
