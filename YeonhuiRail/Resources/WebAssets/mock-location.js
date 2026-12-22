(() => {
  'use strict';
  if (location.protocol !== 'https:') return;
  let latitude = MOCK_LATITUDE, longitude = MOCK_LONGITUDE;
  let jitter = MOCK_JITTER;
  let nextId = 1;
  const watches = new Map();
  let timer = null;
  const position = () => {
    let lat = latitude, lon = longitude;
    if (jitter) {
      const distance = 5 * Math.sqrt(Math.random()) / 6371000;
      const bearing = Math.random() * 2 * Math.PI;
      const lat1 = latitude * Math.PI / 180, lon1 = longitude * Math.PI / 180;
      const lat2 = Math.asin(Math.sin(lat1) * Math.cos(distance) + Math.cos(lat1) * Math.sin(distance) * Math.cos(bearing));
      const lon2 = lon1 + Math.atan2(Math.sin(bearing) * Math.sin(distance) * Math.cos(lat1), Math.cos(distance) - Math.sin(lat1) * Math.sin(lat2));
      lat = lat2 * 180 / Math.PI;
      lon = ((lon2 * 180 / Math.PI + 540) % 360) - 180;
    }
    return {
    coords: { latitude: lat, longitude: lon, accuracy: jitter ? 5 : 10, altitude: null,
      altitudeAccuracy: null, heading: null, speed: null },
    timestamp: Date.now()
  }; };
  const deliver = callback => setTimeout(() => callback(position()), 0);
  const updateTimer = () => {
    if (timer !== null) { clearInterval(timer); timer = null; }
    if (jitter && watches.size) timer = setInterval(() => {
      for (const [id, callback] of watches) {
        if (watches.has(id)) callback(position());
      }
    }, 3000);
  };
  const mock = {
    getCurrentPosition(success) {
      if (typeof success !== 'function') throw new TypeError('success callback required');
      deliver(success);
    },
    watchPosition(success) {
      if (typeof success !== 'function') throw new TypeError('success callback required');
      const id = nextId++;
      watches.set(id, success);
      updateTimer();
      setTimeout(() => { if (watches.has(id)) success(position()); }, 0);
      return id;
    },
    clearWatch(id) { watches.delete(id); updateTimer(); }
  };
  Object.defineProperty(navigator, 'geolocation', { configurable: true, value: mock });
  window.__locationWebTestUpdate = (lat, lon, enableJitter) => {
    latitude = lat;
    longitude = lon;
    jitter = enableJitter;
    updateTimer();
    for (const [id, callback] of watches) {
      setTimeout(() => { if (watches.has(id)) callback(position()); }, 0);
    }
  };
})();
