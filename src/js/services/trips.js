// src/js/services/trips.js
import { sb } from './supabase.js';

export async function createTripRPC({ origin_text, origin_lat, origin_lng, destination_text, dest_lat, dest_lng, mode='ride', vehicle_type='economy' }) {
  const { data, error } = await sb.rpc('create_trip_rpc', {
    p_origin_text: origin_text,
    p_origin_lat: origin_lat,
    p_origin_lng: origin_lng,
    p_destination_text: destination_text,
    p_dest_lat: dest_lat,
    p_dest_lng: dest_lng,
    p_mode: mode,
    p_vehicle_type: vehicle_type
  });
  if (error) throw error;
  return data?.[0]?.trip_id || null;
}

export async function acceptTripRPC(tripId) {
  const { data, error } = await sb.rpc('accept_trip_rpc', { p_trip_id: tripId });
  if (error) throw error;
  return data?.[0] || null;
}

export async function startTripRPC(tripId) {
  const { data, error } = await sb.rpc('start_trip_rpc', { p_trip_id: tripId });
  if (error) throw error;
  return data?.[0] || null;
}

export async function finishTripRPC(tripId, finalFare=null) {
  const { data, error } = await sb.rpc('finish_trip_rpc', { p_trip_id: tripId, p_final_fare: finalFare });
  if (error) throw error;
  return data?.[0] || null;
}
