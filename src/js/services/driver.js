// src/js/services/driver.js
import { sb } from './supabase.js';

let watchId = null;
let lastSent = 0;
const THROTTLE_MS = 3000;

export async function setDriverAvailable(available) {
  const { data, error } = await sb.rpc('set_driver_available_rpc', { p_available: available });
  if (error) throw error;
  if (available) startLocationWatch(); else stopLocationWatch();
  return data;
}

async function upsertDriverLocation(lat, lng, heading=null, speed=null, accuracy=null) {
  const user = await sb.auth.getUser();
  const uid = user?.data?.user?.id;
  if (!uid) return;
  return sb.from('driver_locations')
    .upsert({
      driver_id: uid,
      latitude: lat,
      longitude: lng,
      heading,
      speed,
      accuracy,
      updated_at: new Date().toISOString()
    }, { onConflict: 'driver_id' });
}

function startLocationWatch() {
  if (!navigator.geolocation) return console.warn('No geolocation');
  if (watchId) return;
  watchId = navigator.geolocation.watchPosition(async pos => {
    const now = Date.now();
    if (now - lastSent < THROTTLE_MS) return;
    lastSent = now;
    const { latitude, longitude, heading, speed, accuracy } = pos.coords;
    try { await upsertDriverLocation(latitude, longitude, heading, speed, accuracy); } catch (e) { console.warn(e); }
  }, err => {
    console.warn('geo err', err);
  }, { enableHighAccuracy: true, maximumAge: 2000, timeout: 10000 });
}

function stopLocationWatch() {
  if (watchId) { navigator.geolocation.clearWatch(watchId); watchId = null; }
}
