/**
 * Weather Glass Web App
 * - Open-Meteo geocoding + forecast
 * - i18n zh/en
 * - localStorage for theme/unit/lang/favorites/recent
 * - resilient rendering and error handling
 */
(() => {
  const API = {
    geo: 'https://geocoding-api.open-meteo.com/v1/search',
    weather: 'https://api.open-meteo.com/v1/forecast'
  };

  const STORAGE = {
    theme: 'wg_theme',
    unit: 'wg_unit',
    lang: 'wg_lang',
    fav: 'wg_fav',
    recent: 'wg_recent'
  };

  const I18N = {
    zh: {
      hourly: '每小時預報', daily: '7 天預報', details: '現在資訊', fav: '收藏城市', recent: '最近搜尋',
      humidity: '濕度', wind: '風速', rain: '降雨機率', feels: '體感溫度',
      now: '現在', geoloc: '目前位置',
      noInput: '請輸入城市名稱', cityNotFound: '找不到城市',
      fetchFail: '讀取天氣失敗，請稍後再試', updated: '天氣已更新',
      saved: '已加入收藏', removed: '已移除收藏',
      empty: '尚無資料', refreshing: '更新中...'
    },
    en: {
      hourly: 'Hourly Forecast', daily: '7-Day Forecast', details: 'Current Details', fav: 'Favorites', recent: 'Recent',
      humidity: 'Humidity', wind: 'Wind', rain: 'Rain Chance', feels: 'Feels Like',
      now: 'Now', geoloc: 'My location',
      noInput: 'Please enter a city', cityNotFound: 'City not found',
      fetchFail: 'Unable to load weather data', updated: 'Weather refreshed',
      saved: 'Saved to favorites', removed: 'Removed from favorites',
      empty: 'No data', refreshing: 'Refreshing...'
    }
  };

  const state = {
    lang: 'zh',
    theme: 'light',
    unit: 'celsius',
    cityLabel: '',
    lat: null,
    lon: null,
    weather: null,
    favorites: [],
    recents: []
  };

  const dom = {
    searchForm: document.getElementById('searchForm'),
    cityInput: document.getElementById('cityInput'),
    refreshBtn: document.getElementById('refreshBtn'),
    themeBtn: document.getElementById('themeBtn'),
    unitBtn: document.getElementById('unitBtn'),
    langSelect: document.getElementById('langSelect'),
    heroCard: document.getElementById('heroCard'),
    hourlyTitle: document.getElementById('hourlyTitle'),
    hourlyList: document.getElementById('hourlyList'),
    dailyTitle: document.getElementById('dailyTitle'),
    dailyList: document.getElementById('dailyList'),
    detailsTitle: document.getElementById('detailsTitle'),
    detailsGrid: document.getElementById('detailsGrid'),
    favTitle: document.getElementById('favTitle'),
    recentTitle: document.getElementById('recentTitle'),
    favList: document.getElementById('favList'),
    recentList: document.getElementById('recentList'),
    toast: document.getElementById('toast')
  };

  const t = (k) => I18N[state.lang]?.[k] ?? k;

  function safeJsonParse(raw, fallback) {
    try {
      const parsed = JSON.parse(raw);
      return parsed ?? fallback;
    } catch {
      return fallback;
    }
  }

  function showToast(msg) {
    dom.toast.textContent = msg;
    dom.toast.classList.add('show');
    clearTimeout(showToast.timer);
    showToast.timer = setTimeout(() => dom.toast.classList.remove('show'), 2200);
  }

  function weatherVisual(code) {
    const map = {
      0: ['☀️', 'Clear'],
      1: ['🌤️', 'Mainly clear'], 2: ['⛅', 'Partly cloudy'], 3: ['☁️', 'Cloudy'],
      45: ['🌫️', 'Fog'], 48: ['🌫️', 'Fog'],
      51: ['🌦️', 'Drizzle'], 53: ['🌦️', 'Drizzle'], 55: ['🌧️', 'Heavy drizzle'],
      61: ['🌧️', 'Rain'], 63: ['🌧️', 'Rain'], 65: ['🌧️', 'Heavy rain'],
      71: ['❄️', 'Snow'], 73: ['❄️', 'Snow'], 75: ['❄️', 'Heavy snow'],
      95: ['⛈️', 'Thunderstorm'], 96: ['⛈️', 'Thunderstorm'], 99: ['⛈️', 'Thunderstorm']
    };
    return map[code] ?? ['🌥️', 'Unknown'];
  }

  function loadPreferences() {
    const locale = Intl.DateTimeFormat().resolvedOptions().locale.toLowerCase();
    state.lang = localStorage.getItem(STORAGE.lang) || (navigator.language.toLowerCase().startsWith('zh') ? 'zh' : 'en');
    state.theme = localStorage.getItem(STORAGE.theme) || (window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light');
    state.unit = localStorage.getItem(STORAGE.unit) || (locale.includes('us') ? 'fahrenheit' : 'celsius');
    state.favorites = safeJsonParse(localStorage.getItem(STORAGE.fav) || '[]', []);
    state.recents = safeJsonParse(localStorage.getItem(STORAGE.recent) || '[]', []);

    document.body.classList.toggle('dark', state.theme === 'dark');
    dom.langSelect.value = state.lang;
    dom.unitBtn.textContent = state.unit === 'celsius' ? '°C' : '°F';
  }

  function persist() {
    localStorage.setItem(STORAGE.lang, state.lang);
    localStorage.setItem(STORAGE.theme, state.theme);
    localStorage.setItem(STORAGE.unit, state.unit);
    localStorage.setItem(STORAGE.fav, JSON.stringify(state.favorites));
    localStorage.setItem(STORAGE.recent, JSON.stringify(state.recents));
  }

  function setStaticTexts() {
    dom.hourlyTitle.textContent = t('hourly');
    dom.dailyTitle.textContent = t('daily');
    dom.detailsTitle.textContent = t('details');
    dom.favTitle.textContent = t('fav');
    dom.recentTitle.textContent = t('recent');
  }

  function updateRecents(record) {
    state.recents = [record, ...state.recents.filter((x) => !(x.lat === record.lat && x.lon === record.lon))].slice(0, 8);
  }

  function formatHour(iso, isFirst) {
    if (isFirst) return t('now');
    const locale = state.lang === 'zh' ? 'zh-TW' : 'en-US';
    return new Date(iso).toLocaleTimeString(locale, { hour: '2-digit', minute: '2-digit', hour12: false });
  }

  async function geocodeCity(city) {
    const url = `${API.geo}?name=${encodeURIComponent(city)}&count=1&language=${state.lang}`;
    const response = await fetch(url);
    if (!response.ok) throw new Error('GEOCODE_FAILED');
    const data = await response.json();
    if (!data?.results?.length) return null;
    const r = data.results[0];
    return {
      name: `${r.name}${r.admin1 ? `, ${r.admin1}` : ''}${r.country ? `, ${r.country}` : ''}`,
      lat: Number(r.latitude),
      lon: Number(r.longitude)
    };
  }

  async function fetchWeather(lat, lon) {
    const timezone = Intl.DateTimeFormat().resolvedOptions().timeZone || 'auto';
    const params = new URLSearchParams({
      latitude: String(lat),
      longitude: String(lon),
      timezone,
      temperature_unit: state.unit,
      forecast_days: '7',
      current: 'temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code',
      hourly: 'temperature_2m,weather_code,precipitation_probability',
      daily: 'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max'
    });

    const response = await fetch(`${API.weather}?${params.toString()}`);
    if (!response.ok) throw new Error('WEATHER_FAILED');
    return response.json();
  }

  function renderLists() {
    const favHtml = state.favorites.map((x) => (
      `<button class="chip" data-type="fav" data-payload="${encodeURIComponent(JSON.stringify(x))}">${x.name} ⭐</button>`
    )).join('');

    const recentHtml = state.recents.map((x) => (
      `<button class="chip" data-type="recent" data-payload="${encodeURIComponent(JSON.stringify(x))}">${x.name}</button>`
    )).join('');

    dom.favList.innerHTML = favHtml || `<span class="empty">${t('empty')}</span>`;
    dom.recentList.innerHTML = recentHtml || `<span class="empty">${t('empty')}</span>`;
  }

  function renderWeather() {
    const data = state.weather;
    if (!data?.current || !data?.hourly || !data?.daily) {
      dom.heroCard.innerHTML = `<p class="empty">${t('fetchFail')}</p>`;
      dom.hourlyList.innerHTML = '';
      dom.dailyList.innerHTML = '';
      dom.detailsGrid.innerHTML = '';
      return;
    }

    const current = data.current;
    const unit = state.unit === 'celsius' ? '°C' : '°F';
    const [icon, desc] = weatherVisual(current.weather_code);

    dom.heroCard.innerHTML = `
      <div>
        <div class="subtle">${state.cityLabel}</div>
        <div class="big-temp">${Math.round(current.temperature_2m)}${unit}</div>
        <div>${desc}</div>
      </div>
      <div class="hero-icon">${icon}</div>
    `;

    const nowTs = Date.now();
    const idx = data.hourly.time.findIndex((x) => new Date(x).getTime() >= nowTs);
    const start = idx >= 0 ? idx : 0;
    const end = Math.min(start + 24, data.hourly.time.length);

    let hourly = '';
    for (let i = start; i < end; i += 1) {
      const [hourIcon] = weatherVisual(data.hourly.weather_code[i]);
      hourly += `
        <article class="hourly-item">
          <div>${formatHour(data.hourly.time[i], i === start)}</div>
          <div>${hourIcon}</div>
          <div><b>${Math.round(data.hourly.temperature_2m[i])}${unit}</b></div>
          <div class="subtle">💧${data.hourly.precipitation_probability[i] ?? '-'}%</div>
        </article>
      `;
    }
    dom.hourlyList.innerHTML = hourly;

    let daily = '';
    for (let i = 0; i < Math.min(7, data.daily.time.length); i += 1) {
      const [dayIcon] = weatherVisual(data.daily.weather_code[i]);
      const day = new Date(data.daily.time[i]).toLocaleDateString(state.lang === 'zh' ? 'zh-TW' : 'en-US', { weekday: 'short' });
      daily += `
        <article class="daily-row">
          <div>${day}</div>
          <div>${dayIcon}</div>
          <div>${Math.round(data.daily.temperature_2m_min[i])}/${Math.round(data.daily.temperature_2m_max[i])}${unit}</div>
        </article>
      `;
    }
    dom.dailyList.innerHTML = daily;

    dom.detailsGrid.innerHTML = `
      <div class="detail-item">${t('feels')}: <b>${Math.round(current.apparent_temperature)}${unit}</b></div>
      <div class="detail-item">${t('humidity')}: <b>${current.relative_humidity_2m}%</b></div>
      <div class="detail-item">${t('wind')}: <b>${current.wind_speed_10m} km/h</b></div>
      <div class="detail-item">${t('rain')}: <b>${data.daily.precipitation_probability_max?.[0] ?? '-'}%</b></div>
    `;
  }

  async function loadCityByName(city) {
    try {
      const found = await geocodeCity(city);
      if (!found) {
        showToast(t('cityNotFound'));
        return;
      }
      await loadCoords(found.lat, found.lon, found.name, true);
    } catch {
      showToast(t('fetchFail'));
    }
  }

  async function loadCoords(lat, lon, name, saveRecent = false) {
    try {
      state.lat = lat;
      state.lon = lon;
      state.cityLabel = name;
      state.weather = await fetchWeather(lat, lon);
      if (saveRecent) updateRecents({ name, lat, lon });
      persist();
      renderWeather();
      renderLists();
    } catch {
      showToast(t('fetchFail'));
    }
  }

  async function refreshWeather() {
    if (state.lat == null || state.lon == null) return;
    showToast(t('refreshing'));
    await loadCoords(state.lat, state.lon, state.cityLabel, false);
    showToast(t('updated'));
  }

  function toggleFavorite() {
    if (state.lat == null || state.lon == null) return;
    const idx = state.favorites.findIndex((x) => x.lat === state.lat && x.lon === state.lon);
    if (idx >= 0) {
      state.favorites.splice(idx, 1);
      showToast(t('removed'));
    } else {
      state.favorites.unshift({ name: state.cityLabel, lat: state.lat, lon: state.lon });
      state.favorites = state.favorites.slice(0, 12);
      showToast(t('saved'));
    }
    persist();
    renderLists();
  }

  function bindEvents() {
    dom.searchForm.addEventListener('submit', (event) => {
      event.preventDefault();
      const city = dom.cityInput.value.trim();
      if (!city) return showToast(t('noInput'));
      loadCityByName(city);
      dom.cityInput.value = '';
    });

    dom.refreshBtn.addEventListener('click', refreshWeather);

    dom.themeBtn.addEventListener('click', () => {
      state.theme = state.theme === 'dark' ? 'light' : 'dark';
      document.body.classList.toggle('dark', state.theme === 'dark');
      persist();
    });

    dom.unitBtn.addEventListener('click', async () => {
      state.unit = state.unit === 'celsius' ? 'fahrenheit' : 'celsius';
      dom.unitBtn.textContent = state.unit === 'celsius' ? '°C' : '°F';
      persist();
      await refreshWeather();
    });

    dom.langSelect.addEventListener('change', async () => {
      state.lang = dom.langSelect.value;
      setStaticTexts();
      persist();
      renderLists();
      if (state.lat != null && state.lon != null) {
        await refreshWeather();
      }
    });

    dom.heroCard.addEventListener('dblclick', toggleFavorite);

    document.addEventListener('click', async (event) => {
      const target = event.target.closest('[data-payload]');
      if (!target) return;
      const payload = safeJsonParse(decodeURIComponent(target.dataset.payload), null);
      if (!payload?.lat || !payload?.lon) return;
      await loadCoords(payload.lat, payload.lon, payload.name, true);
    });
  }

  function initWithGeo() {
    if (!navigator.geolocation) {
      loadCityByName('Taipei');
      return;
    }

    navigator.geolocation.getCurrentPosition(
      async (position) => {
        const lat = position.coords.latitude;
        const lon = position.coords.longitude;
        await loadCoords(lat, lon, t('geoloc'), true);
      },
      () => loadCityByName('Taipei'),
      { timeout: 7000 }
    );
  }

  function init() {
    loadPreferences();
    setStaticTexts();
    renderLists();
    bindEvents();
    initWithGeo();
  }

  init();
})();
