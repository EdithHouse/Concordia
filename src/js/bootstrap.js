// src/js/bootstrap.js
import * as Trips from './services/trips.js';
import * as Driver from './services/driver.js';
import * as Maps from './maps/maplibre.js';
import * as Auth from './components/auth.js';
import { sb, getUser } from './services/supabase.js';

// expose API for compatibility
window.ConcordiaTrips = {
  create: async (opts) => { return await Trips.createTripRPC(opts); },
  accept: async (tripId) => { return await Trips.acceptTripRPC(tripId); },
  start: async (tripId) => { return await Trips.startTripRPC(tripId); },
  finish: async (tripId, fare) => { return await Trips.finishTripRPC(tripId, fare); },
  goOnline: async (available) => { return await Driver.setDriverAvailable(available); }
};

window.ConcordiaMap = { loadMapLibre: Maps.loadMapLibre, createMap: Maps.createMap };

export async function initApp(root) {
  if (!root) return;
  root.innerHTML = '';

  const header = document.createElement('div');
  header.innerHTML = `
    <h1 style="margin:0 0 8px 0; font-size:20px">Concordia</h1>
    <div id="auth-area"></div>
    <div id="controls" style="display:none; margin-top:12px"></div>
  `;
  root.appendChild(header);

  const mapWrap = document.createElement('div');
  mapWrap.id = 'map-wrap';
  mapWrap.style = 'width:100%; height:420px; margin-top:14px; border-radius:12px; overflow:hidden; background:#000';
  const mapDiv = document.createElement('div');
  mapDiv.id = 'map';
  mapDiv.style = 'width:100%; height:100%';
  mapWrap.appendChild(mapDiv);
  root.appendChild(mapWrap);

  // auth UI
  const authArea = header.querySelector('#auth-area');
  renderAuthForm(authArea);

  // controls area
  const controls = header.querySelector('#controls');
  controls.innerHTML = `
    <button id="btn-online">Go Online</button>
    <button id="btn-request">Request Ride</button>
    <div id="last-action" style="margin-top:8px;color:#bfbfbf"></div>
  `;

  controls.querySelector('#btn-online').addEventListener('click', async () => {
    const current = controls.querySelector('#btn-online').dataset.online === 'true';
    try {
      await Driver.setDriverAvailable(!current);
      controls.querySelector('#btn-online').dataset.online = (!current).toString();
      controls.querySelector('#btn-online').textContent = !current ? 'Go Offline' : 'Go Online';
      controls.querySelector('#last-action').textContent = `Driver available: ${!current}`;
    } catch (e) { console.error(e); controls.querySelector('#last-action').textContent = 'Error toggling online'; }
  });

  controls.querySelector('#btn-request').addEventListener('click', async () => {
    try {
      // simple demo: request a trip using current geolocation as origin and a small offset as destination
      const pos = await new Promise((res, rej) => navigator.geolocation.getCurrentPosition(res, rej, { enableHighAccuracy: true }));
      const origin_lat = pos.coords.latitude;
      const origin_lng = pos.coords.longitude;
      const dest_lat = origin_lat + 0.01;
      const dest_lng = origin_lng + 0.01;
      const tripId = await Trips.createTripRPC({ origin_text: 'Mi ubicación', origin_lat, origin_lng, destination_text: 'Destino', dest_lat, dest_lng, mode:'ride' });
      controls.querySelector('#last-action').textContent = `Trip requested: ${tripId}`;
    } catch (e) { console.error(e); controls.querySelector('#last-action').textContent = 'Error requesting trip'; }
  });

  // show controls after sign in
  Auth.onAuthStateChange((event, session) => {
    if (session?.access_token) {
      controls.style.display = 'block';
      // load map
      Maps.loadMapLibre(() => Maps.createMap('map'));
    } else {
      controls.style.display = 'none';
    }
    renderAuthForm(authArea);
  });

}

function renderAuthForm(container) {
  container.innerHTML = '';
  const sessionPromise = sb.auth.getSession();
  sessionPromise.then(({ data }) => {
    const session = data?.session;
    if (session && session.user) {
      const info = document.createElement('div');
      info.innerHTML = `<div>Logged in as ${session.user.email} <button id="btn-signout">Sign out</button></div>`;
      container.appendChild(info);
      info.querySelector('#btn-signout').addEventListener('click', async () => { await Auth.signOut(); });
    } else {
      const form = document.createElement('div');
      form.innerHTML = `
        <input id="email" placeholder="email" style="padding:8px; width:200px; margin-right:6px" />
        <input id="pass" type="password" placeholder="password" style="padding:8px; width:160px; margin-right:6px" />
        <button id="btn-signin">Sign in</button>
        <button id="btn-signup">Sign up</button>
      `;
      container.appendChild(form);
      form.querySelector('#btn-signin').addEventListener('click', async () => {
        const email = form.querySelector('#email').value;
        const pass = form.querySelector('#pass').value;
        try { await Auth.signIn(email, pass); } catch (e) { console.error(e); alert('Sign in failed'); }
      });
      form.querySelector('#btn-signup').addEventListener('click', async () => {
        const email = form.querySelector('#email').value;
        const pass = form.querySelector('#pass').value;
        try { await Auth.signUp(email, pass); alert('Check your email for confirmation (if enabled)'); } catch (e) { console.error(e); alert('Sign up failed'); }
      });
    }
  }).catch(err => { console.warn(err); });
}
