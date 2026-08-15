// src/js/maps/maplibre.js
export function loadMapLibre(callback){
  if (window.maplibregl) return callback();
  const s = document.createElement('script');
  s.src = 'https://unpkg.com/maplibre-gl@2.4.0/dist/maplibre-gl.js';
  document.head.appendChild(s);
  const link = document.createElement('link');
  link.rel = 'stylesheet';
  link.href = 'https://unpkg.com/maplibre-gl@2.4.0/dist/maplibre-gl.css';
  document.head.appendChild(link);
  s.onload = () => callback();
}

export function createMap(containerId, center=[-79.5167, 8.9833], zoom=12){
  if (!window.maplibregl) {
    console.warn('MapLibre not loaded yet');
  }
  const map = new maplibregl.Map({
    container: containerId,
    style: {
      version: 8,
      sources: {
        'osm-tiles': {
          type: 'raster',
          tiles: ['https://tile.openstreetmap.org/{z}/{x}/{y}.png'],
          tileSize: 256
        }
      },
      layers: [{ id: 'osm', type: 'raster', source: 'osm-tiles' }]
    },
    center: center,
    zoom: zoom
  });
  return map;
}
