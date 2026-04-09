import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const WeatherApp());
}

/// App-level shell: owns persisted language/theme/unit preferences.
class WeatherApp extends StatefulWidget {
  const WeatherApp({super.key});

  @override
  State<WeatherApp> createState() => _WeatherAppState();
}

class _WeatherAppState extends State<WeatherApp> {
  ThemeMode _themeMode = ThemeMode.system;
  Locale _locale = const Locale('zh');
  bool _useFahrenheit = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _initPrefs();
  }

  Future<void> _initPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final systemLocale = WidgetsBinding.instance.platformDispatcher.locale;
    final langCode = prefs.getString('lang') ?? (systemLocale.languageCode.startsWith('zh') ? 'zh' : 'en');

    final localeTag = systemLocale.toLanguageTag().toLowerCase();
    final defaultUseF = localeTag.contains('-us');
    final themeStr = prefs.getString('theme') ?? 'system';

    setState(() {
      _locale = Locale(langCode);
      _useFahrenheit = prefs.getBool('useFahrenheit') ?? defaultUseF;
      _themeMode = switch (themeStr) {
        'dark' => ThemeMode.dark,
        'light' => ThemeMode.light,
        _ => ThemeMode.system,
      };
      _ready = true;
    });
  }

  Future<void> _saveTheme(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    final value = switch (mode) {
      ThemeMode.dark => 'dark',
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
    };
    await prefs.setString('theme', value);
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const MaterialApp(home: Scaffold(body: Center(child: CircularProgressIndicator())));
    }

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: _locale,
      themeMode: _themeMode,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.blue,
        scaffoldBackgroundColor: const Color(0xFFE8F2FF),
      ),
      darkTheme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF0F1B32),
      ),
      home: WeatherHome(
        locale: _locale,
        useFahrenheit: _useFahrenheit,
        onToggleLang: () async {
          final newLocale = _locale.languageCode == 'zh' ? const Locale('en') : const Locale('zh');
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('lang', newLocale.languageCode);
          setState(() => _locale = newLocale);
        },
        onToggleUnit: () async {
          final prefs = await SharedPreferences.getInstance();
          setState(() => _useFahrenheit = !_useFahrenheit);
          await prefs.setBool('useFahrenheit', _useFahrenheit);
        },
        onCycleTheme: () async {
          final next = switch (_themeMode) {
            ThemeMode.system => ThemeMode.light,
            ThemeMode.light => ThemeMode.dark,
            ThemeMode.dark => ThemeMode.system,
          };
          setState(() => _themeMode = next);
          await _saveTheme(next);
        },
      ),
    );
  }
}

class WeatherHome extends StatefulWidget {
  const WeatherHome({
    super.key,
    required this.locale,
    required this.useFahrenheit,
    required this.onToggleLang,
    required this.onToggleUnit,
    required this.onCycleTheme,
  });

  final Locale locale;
  final bool useFahrenheit;
  final VoidCallback onToggleLang;
  final VoidCallback onToggleUnit;
  final VoidCallback onCycleTheme;

  @override
  State<WeatherHome> createState() => _WeatherHomeState();
}

class _WeatherHomeState extends State<WeatherHome> {
  final TextEditingController _searchController = TextEditingController();

  bool _loading = false;
  String _cityLabel = 'Taipei';
  double? _lat;
  double? _lon;
  Map<String, dynamic>? _weather;
  List<Map<String, dynamic>> _favorites = [];
  List<Map<String, dynamic>> _recents = [];

  String tr(String zh, String en) => widget.locale.languageCode == 'zh' ? zh : en;

  @override
  void initState() {
    super.initState();
    _loadLists().then((_) => searchCity('Taipei'));
  }

  @override
  void didUpdateWidget(covariant WeatherHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.useFahrenheit != widget.useFahrenheit && _lat != null && _lon != null) {
      refreshWeather();
    }
  }

  Future<void> _loadLists() async {
    final prefs = await SharedPreferences.getInstance();
    _favorites = _decodeCityList(prefs.getString('favorites') ?? '[]');
    _recents = _decodeCityList(prefs.getString('recents') ?? '[]');
    if (mounted) setState(() {});
  }

  List<Map<String, dynamic>> _decodeCityList(String raw) {
    try {
      final parsed = jsonDecode(raw);
      if (parsed is! List) return [];
      return parsed
          .whereType<Map>()
          .map((e) => {
                'name': e['name']?.toString() ?? '',
                'lat': (e['lat'] as num?)?.toDouble(),
                'lon': (e['lon'] as num?)?.toDouble(),
              })
          .where((e) => e['name']!.isNotEmpty && e['lat'] != null && e['lon'] != null)
          .cast<Map<String, dynamic>>()
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveLists() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('favorites', jsonEncode(_favorites));
    await prefs.setString('recents', jsonEncode(_recents));
  }

  Future<Map<String, dynamic>?> _geocode(String query) async {
    final uri = Uri.parse(
      'https://geocoding-api.open-meteo.com/v1/search?name=${Uri.encodeComponent(query)}&count=1&language=${widget.locale.languageCode}',
    );

    final response = await http.get(uri);
    if (response.statusCode != 200) return null;

    final data = jsonDecode(response.body);
    final results = data['results'];
    if (results is! List || results.isEmpty) return null;

    final first = results.first;
    return {
      'name': '${first['name']}${first['admin1'] != null ? ', ${first['admin1']}' : ''}${first['country'] != null ? ', ${first['country']}' : ''}',
      'lat': (first['latitude'] as num?)?.toDouble(),
      'lon': (first['longitude'] as num?)?.toDouble(),
    };
  }

  Future<Map<String, dynamic>?> _fetchWeather(double lat, double lon) async {
    final unit = widget.useFahrenheit ? 'fahrenheit' : 'celsius';
    final uri = Uri.parse(
      'https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon'
      '&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code'
      '&hourly=temperature_2m,weather_code,precipitation_probability'
      '&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max'
      '&forecast_days=7&timezone=auto&temperature_unit=$unit',
    );

    final response = await http.get(uri);
    if (response.statusCode != 200) return null;

    final data = jsonDecode(response.body);
    if (data is! Map<String, dynamic>) return null;
    if (data['current'] == null || data['hourly'] == null || data['daily'] == null) return null;
    return data;
  }

  Future<void> searchCity(String query) async {
    if (query.trim().isEmpty) {
      _toast(tr('請輸入城市', 'Please enter a city'));
      return;
    }

    setState(() => _loading = true);
    try {
      final city = await _geocode(query.trim());
      if (city == null || city['lat'] == null || city['lon'] == null) {
        _toast(tr('找不到城市', 'City not found'));
        return;
      }

      await _loadWeatherAt(
        lat: city['lat'] as double,
        lon: city['lon'] as double,
        name: city['name'] as String,
        pushRecent: true,
      );
    } catch (_) {
      _toast(tr('查詢失敗，請稍後再試', 'Search failed, please try again'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadWeatherAt({
    required double lat,
    required double lon,
    required String name,
    required bool pushRecent,
  }) async {
    final weather = await _fetchWeather(lat, lon);
    if (weather == null) {
      _toast(tr('天氣 API 失敗', 'Weather API failed'));
      return;
    }

    _lat = lat;
    _lon = lon;
    _cityLabel = name;
    _weather = weather;

    if (pushRecent) {
      _recents = [
        {'name': name, 'lat': lat, 'lon': lon},
        ..._recents.where((e) => e['name'] != name),
      ].take(8).toList();
      await _saveLists();
    }

    if (mounted) setState(() {});
  }

  Future<void> refreshWeather() async {
    if (_lat == null || _lon == null) return;
    final weather = await _fetchWeather(_lat!, _lon!);
    if (weather == null) {
      _toast(tr('刷新失敗', 'Refresh failed'));
      return;
    }
    setState(() => _weather = weather);
    _toast(tr('已更新天氣', 'Weather updated'));
  }

  void toggleFavorite() {
    if (_lat == null || _lon == null) return;
    final idx = _favorites.indexWhere((e) => e['lat'] == _lat && e['lon'] == _lon);
    if (idx >= 0) {
      _favorites.removeAt(idx);
      _toast(tr('已取消收藏', 'Removed from favorites'));
    } else {
      _favorites.insert(0, {'name': _cityLabel, 'lat': _lat, 'lon': _lon});
      _favorites = _favorites.take(12).toList();
      _toast(tr('已加入收藏', 'Added to favorites'));
    }
    _saveLists();
    setState(() {});
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  String iconFromCode(int code) {
    if (code == 0) return '☀️';
    if (code <= 3) return '⛅';
    if (code >= 95) return '⛈️';
    if (code >= 71) return '❄️';
    if (code >= 51) return '🌧️';
    return '☁️';
  }

  @override
  Widget build(BuildContext context) {
    final current = _weather?['current'] as Map<String, dynamic>?;
    final hourly = _weather?['hourly'] as Map<String, dynamic>?;
    final daily = _weather?['daily'] as Map<String, dynamic>?;
    final unit = widget.useFahrenheit ? '°F' : '°C';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Weather Glass'),
        actions: [
          IconButton(onPressed: widget.onCycleTheme, icon: const Icon(Icons.brightness_6)),
          IconButton(onPressed: widget.onToggleLang, icon: const Icon(Icons.language)),
          TextButton(
            onPressed: widget.onToggleUnit,
            child: Text(unit, style: const TextStyle(color: Colors.white)),
          ),
          IconButton(onPressed: refreshWeather, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        decoration: InputDecoration(
                          hintText: tr('搜尋城市', 'Search city'),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onSubmitted: searchCity,
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => searchCity(_searchController.text),
                      child: Text(tr('搜尋', 'Search')),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                if (current != null)
                  Card(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onDoubleTap: toggleFavorite,
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(_cityLabel, style: Theme.of(context).textTheme.titleLarge),
                                  const SizedBox(height: 8),
                                  TweenAnimationBuilder<double>(
                                    duration: const Duration(milliseconds: 350),
                                    tween: Tween(begin: 0, end: (current['temperature_2m'] as num).toDouble()),
                                    builder: (_, value, __) => Text(
                                      '${value.toStringAsFixed(0)}$unit',
                                      style: const TextStyle(fontSize: 56, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      Chip(label: Text('${tr('體感', 'Feels')}: ${current['apparent_temperature']}$unit')),
                                      Chip(label: Text('${tr('濕度', 'Humidity')}: ${current['relative_humidity_2m']}%')),
                                      Chip(label: Text('${tr('風速', 'Wind')}: ${current['wind_speed_10m']} km/h')),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(iconFromCode((current['weather_code'] as num).toInt()), style: const TextStyle(fontSize: 52)),
                          ],
                        ),
                      ),
                    ),
                  ),

                if (hourly != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('每小時預報', 'Hourly Forecast')),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 104,
                            child: ListView.builder(
                              scrollDirection: Axis.horizontal,
                              itemCount: 24,
                              itemBuilder: (_, index) {
                                final tArr = (hourly['temperature_2m'] as List<dynamic>);
                                final cArr = (hourly['weather_code'] as List<dynamic>);
                                final timeArr = (hourly['time'] as List<dynamic>);
                                final pArr = (hourly['precipitation_probability'] as List<dynamic>?);
                                if (index >= tArr.length || index >= cArr.length || index >= timeArr.length) {
                                  return const SizedBox.shrink();
                                }
                                final hourText = DateFormat.H(widget.locale.languageCode).format(DateTime.parse(timeArr[index].toString()));
                                return Container(
                                  width: 88,
                                  margin: const EdgeInsets.only(right: 8),
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                    children: [
                                      Text('$hourText:00', style: const TextStyle(fontSize: 12)),
                                      Text(iconFromCode((cArr[index] as num).toInt())),
                                      Text('${(tArr[index] as num).toStringAsFixed(0)}$unit', style: const TextStyle(fontWeight: FontWeight.bold)),
                                      Text('💧${pArr != null && index < pArr.length ? pArr[index] : '-'}%', style: const TextStyle(fontSize: 11)),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                if (daily != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('7 天預報', '7-Day Forecast')),
                          const SizedBox(height: 8),
                          for (int i = 0; i < 7; i++)
                            if (i < (daily['time'] as List).length)
                              ListTile(
                                dense: true,
                                leading: Text(iconFromCode((daily['weather_code'][i] as num).toInt())),
                                title: Text(DateFormat.E(widget.locale.languageCode).format(DateTime.parse(daily['time'][i].toString()))),
                                trailing: Text('${daily['temperature_2m_min'][i]}/${daily['temperature_2m_max'][i]}$unit'),
                              ),
                        ],
                      ),
                    ),
                  ),

                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr('收藏與最近搜尋', 'Favorites & Recent')),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _favorites
                              .map((e) => ActionChip(
                                    label: Text('${e['name']} ⭐'),
                                    onPressed: () => _loadWeatherAt(
                                      lat: e['lat'] as double,
                                      lon: e['lon'] as double,
                                      name: e['name'] as String,
                                      pushRecent: true,
                                    ),
                                  ))
                              .toList(),
                        ),
                        const SizedBox(height: 10),
                        Text(tr('最近搜尋', 'Recent')),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _recents
                              .map((e) => ActionChip(
                                    label: Text(e['name'] as String),
                                    onPressed: () => _loadWeatherAt(
                                      lat: e['lat'] as double,
                                      lon: e['lon'] as double,
                                      name: e['name'] as String,
                                      pushRecent: true,
                                    ),
                                  ))
                              .toList(),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
