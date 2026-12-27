
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const WeatherApp());
}

class WeatherApp extends StatelessWidget {
  const WeatherApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Weather App',
      theme: ThemeData(
        colorSchemeSeed: Colors.blue,
        useMaterial3: true,
      ),
      home: const WeatherHome(),
    );
  }
}

// WEATHER MODELS

class City {
  final String name;
  final String country;
  final double latitude;
  final double longitude;

  City({
    required this.name,
    required this.country,
    required this.latitude,
    required this.longitude,
  });

  factory City.fromJson(Map<String, dynamic> json) {
    return City(
      name: json['name'] ?? '',
      country: json['country'] ?? '',
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
    );
  }
}

class ForecastDay {
  final String date;
  final double maxTemp;
  final double minTemp;
  final int weatherCode;

  ForecastDay({
    required this.date,
    required this.maxTemp,
    required this.minTemp,
    required this.weatherCode,
  });
}

class WeatherData {
  final String city;
  final double temperature;
  final double windSpeed;
  final int weatherCode;
  final List<ForecastDay> forecast;

  WeatherData({
    required this.city,
    required this.temperature,
    required this.windSpeed,
    required this.weatherCode,
    required this.forecast,
  });

  factory WeatherData.fromJson(
    Map<String, dynamic> json,
    String city,
  ) {
    final daily = json['daily'];

    List<ForecastDay> days = [];

    for (int i = 0; i < daily['time'].length; i++) {
      days.add(
        ForecastDay(
          date: daily['time'][i],
          maxTemp: (daily['temperature_2m_max'][i] as num).toDouble(),
          minTemp: (daily['temperature_2m_min'][i] as num).toDouble(),
          weatherCode: daily['weather_code'][i],
        ),
      );
    }

    return WeatherData(
      city: city,
      temperature:
          (json['current']['temperature_2m'] as num).toDouble(),
      windSpeed:
          (json['current']['wind_speed_10m'] as num).toDouble(),
      weatherCode: json['current']['weather_code'],
      forecast: days,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'city': city,
      'temperature': temperature,
      'windSpeed': windSpeed,
      'weatherCode': weatherCode,
      'forecast': forecast.map((day) => {
        'date': day.date,
        'maxTemp': day.maxTemp,
        'minTemp': day.minTemp,
        'weatherCode': day.weatherCode,
      }).toList(),
    };
  }

  factory WeatherData.fromCache(Map<String, dynamic> json) {
    return WeatherData(
      city: json['city'],
      temperature: (json['temperature'] as num).toDouble(),
      windSpeed: (json['windSpeed'] as num).toDouble(),
      weatherCode: json['weatherCode'],
      forecast: (json['forecast'] as List).map((day) {
        return ForecastDay(
          date: day['date'],
          maxTemp: (day['maxTemp'] as num).toDouble(),
          minTemp: (day['minTemp'] as num).toDouble(),
          weatherCode: day['weatherCode'],
        );
      }).toList(),
    );
  }
}

// WEATHER SERVICE

class WeatherService {
  Future<WeatherData> getWeather(String cityName) async {
    final cityUrl = Uri.https(
      'geocoding-api.open-meteo.com',
      '/v1/search',
      {'name': cityName, 'count': '1', 'language': 'en', 'format': 'json'},
    );

    final cityResponse = await http.get(cityUrl)
        .timeout(const Duration(seconds: 15));

    if (cityResponse.statusCode != 200) {
      throw Exception('Unable to find city. Please try again.');
    }

    final cityJson = jsonDecode(cityResponse.body);
    final results = cityJson['results'];

    if (results == null || results.isEmpty) {
      throw Exception('City not found. Try another city.');
    }

    final city = City.fromJson(results[0]);

    final weatherUrl = Uri.https(
      'api.open-meteo.com',
      '/v1/forecast',
      {
        'latitude': city.latitude.toString(),
        'longitude': city.longitude.toString(),
        'current': 'temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m',
        'daily': 'weather_code,temperature_2m_max,temperature_2m_min',
        'forecast_days': '5',
        'timezone': 'auto',
      },
    );

    final response = await http.get(weatherUrl)
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw Exception('Weather service unavailable.');
    }

    return WeatherData.fromJson(
      jsonDecode(response.body),
      '${city.name}, ${city.country}',
    );
  }
}

// MAIN SCREEN

class WeatherHome extends StatefulWidget {
  const WeatherHome({super.key});

  @override
  State<WeatherHome> createState() => _WeatherHomeState();
}

class _WeatherHomeState extends State<WeatherHome> {
  final TextEditingController searchController =
      TextEditingController();

  final WeatherService service = WeatherService();

  WeatherData? weather;
  bool isLoading = false;
  String? errorMessage;
  bool showingOfflineData = false;

  @override
  void initState() {
    super.initState();
    loadLastWeather();
  }

  Future<void> loadLastWeather() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('last_weather');

    if (saved != null && mounted) {
      setState(() {
        weather = WeatherData.fromCache(jsonDecode(saved));
      });
    }
  }

  Future<void> searchWeather([String? city]) async {
    final name = (city ?? searchController.text).trim();

    if (name.isEmpty) {
      setState(() {
        errorMessage = 'Please enter a city name.';
      });
      return;
    }

    FocusScope.of(context).unfocus();

    setState(() {
      isLoading = true;
      errorMessage = null;
      showingOfflineData = false;
    });

    try {
      final result = await service.getWeather(name);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'last_weather',
        jsonEncode(result.toJson()),
      );

      if (!mounted) return;

      setState(() {
        weather = result;
        isLoading = false;
        searchController.text = result.city.split(',').first;
      });
    } on TimeoutException {
      showError('Connection timed out. Check your internet.');
    } catch (e) {
      if (weather != null) {
        setState(() {
          isLoading = false;
          showingOfflineData = true;
          errorMessage = 'Could not refresh. Showing saved weather.';
        });
      } else {
        showError('No internet connection. Please retry.');
      }
    }
  }

  void showError(String message) {
    if (!mounted) return;
    setState(() {
      isLoading = false;
      errorMessage = message;
    });
  }

  String weatherDescription(int code) {
    if (code == 0) return 'Clear Sky';
    if (code <= 3) return 'Partly Cloudy';
    if (code <= 48) return 'Foggy';
    if (code <= 67) return 'Rainy';
    if (code <= 77) return 'Snowy';
    if (code <= 82) return 'Rain Showers';
    if (code <= 86) return 'Snow Showers';
    if (code >= 95) return 'Thunderstorm';
    return 'Cloudy';
  }

  IconData weatherIcon(int code) {
    if (code == 0) return Icons.wb_sunny_rounded;
    if (code <= 3) return Icons.cloud_rounded;
    if (code <= 48) return Icons.foggy;
    if (code <= 67) return Icons.water_drop_rounded;
    if (code >= 95) return Icons.thunderstorm_rounded;
    return Icons.cloud_queue_rounded;
  }

  String dayName(String date) {
    final parsed = DateTime.parse(date);
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return days[parsed.weekday - 1];
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFEAF3FF),
      appBar: AppBar(
        title: const Text(
          'Weather Forecast',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: Colors.transparent,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: searchController,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => searchWeather(),
                decoration: InputDecoration(
                  hintText: 'Search city (e.g. Chennai)',
                  prefixIcon: const Icon(Icons.location_city),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.search),
                    onPressed: () => searchWeather(),
                  ),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: isLoading
                  ? const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 16),
                          Text('Fetching live weather...'),
                        ],
                      ),
                    )
                  : errorMessage != null && weather == null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.cloud_off,
                                  size: 70,
                                  color: Colors.blueGrey,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  errorMessage!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 17),
                                ),
                                const SizedBox(height: 20),
                                ElevatedButton.icon(
                                  onPressed: () => searchWeather(),
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : weather == null
                          ? const Center(
                              child: Text(
                                'Search for a city to see its weather.',
                                style: TextStyle(fontSize: 16),
                              ),
                            )
                          : buildWeatherContent(),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildWeatherContent() {
    final data = weather!;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        if (showingOfflineData)
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: Colors.orange.shade100,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(errorMessage!),
          ),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF3986E8), Color(0xFF75B7F5)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            children: [
              Text(
                data.city,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 18),
              Icon(
                weatherIcon(data.weatherCode),
                color: Colors.white,
                size: 75,
              ),
              const SizedBox(height: 12),
              Text(
                '${data.temperature.toStringAsFixed(1)}°C',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 55,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                weatherDescription(data.weatherCode),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.air, color: Colors.white),
                  const SizedBox(width: 8),
                  Text(
                    'Wind: ${data.windSpeed.toStringAsFixed(1)} km/h',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 26),
        const Text(
          '5-Day Forecast',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        ...data.forecast.map((day) {
          return Card(
            color: Colors.white,
            margin: const EdgeInsets.only(bottom: 9),
            child: ListTile(
              leading: Icon(
                weatherIcon(day.weatherCode),
                color: Colors.blue,
                size: 30,
              ),
              title: Text(dayName(day.date)),
              subtitle: Text(weatherDescription(day.weatherCode)),
              trailing: Text(
                '${day.maxTemp.toStringAsFixed(0)}° / '
                '${day.minTemp.toStringAsFixed(0)}°C',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          );
        }),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => searchWeather(),
          icon: const Icon(Icons.refresh),
          label: const Text('Refresh Weather'),
        ),
      ],
    );
  }
}
