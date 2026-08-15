// src/js/bootstrap.js
import * as Trips from './services/trips.js';
import * as Driver from './services/driver.js';
import * as Maps from './maps/maplibre.js';

window.ConcordiaTrips = {
  create: async (opts) => { return await Trips.createTripRPC(opts); },
  accept: async (tripId) => { return await Trips.acceptTripRPC(tripId); },
  start: async (tripId) => { return await Trips.startTripRPC(tripId); },
  finish: async (tripId, fare) => { return await Trips.finishTripRPC(tripId, fare); },
  goOnline: async (available) => { return await Driver.setDriverAvailable(available); }
};

// expose map helpers
window.ConcordiaMap = { loadMapLibre: Maps.loadMapLibre, createMap: Maps.createMap };
