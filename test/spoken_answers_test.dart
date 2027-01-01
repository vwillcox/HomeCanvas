import 'package:flutter_test/flutter_test.dart';
import 'package:home_canvas/dashboard/dashboard_model.dart';
import 'package:home_canvas/services/feed_service.dart';
import 'package:home_canvas/services/news_mix.dart';
import 'package:home_canvas/services/spoken_answers.dart';
import 'package:home_canvas/services/weather_service.dart';

final _now = DateTime(2026, 12, 31, 12);

Weather _weather({double feels = 2, String unit = '°C'}) => Weather(
  temperature: 5.4,
  feelsLike: feels,
  tempMax: 7,
  tempMin: -1,
  weatherCode: 3,
  isDay: true,
  label: 'Home',
  unit: unit,
  daily: [
    for (var i = 0; i < 3; i++)
      DailyForecast(
        date: DateTime(2026, 12, 31 + i),
        weatherCode: 61,
        tempMax: 8.0 + i,
        tempMin: 3,
        precipitationChance: 70,
        windMax: 10,
        uvIndexMax: 1,
        sunrise: '08:00',
        sunset: '16:00',
      ),
  ],
);

FeedItem _item(String title, {int hoursAgo = 1}) => FeedItem(
  title: title,
  published: _now.subtract(Duration(hours: hoursAgo)),
);

void main() {
  test('the weather today, tomorrow and later', () {
    final w = _weather();
    expect(
      sayWeatherFor(w, _now),
      'It’s 5 degrees and overcast. A high of 7, and a low of -1. '
      'It should stay dry.',
    );
    expect(
      sayWeatherFor(w, _now, day: 1),
      'Tomorrow: light rain. A high of 9, and a low of 3. '
      'The chance of rain is 70 percent.',
    );
    expect(sayWeatherFor(w, _now, day: 2), startsWith('Saturday: '));
    expect(sayWeatherFor(w, _now, day: 5), isNull);
  });

  test('the temperature, and inside where there is a sensor', () {
    expect(
      sayTemperature(_weather(), indoorC: 20.6),
      'It’s 5 degrees outside. It feels like 2. Inside, it’s 21.',
    );
    expect(sayTemperature(_weather(feels: 5)), 'It’s 5 degrees outside.');
    expect(
      sayTemperature(_weather(feels: 5, unit: '°F'), indoorC: 20),
      'It’s 5 Fahrenheit outside. Inside, it’s 68.',
    );
  });

  test('headlines: a few, each a sentence, a shared story once', () {
    final feeds = [
      (source: const NewsSource(url: 'a'), hidePromos: true),
      (source: const NewsSource(url: 'b'), hidePromos: true),
    ];
    final items = {
      'a': [
        _item('Heathrow abattoir closes after flood'),
        for (var i = 0; i < 6; i++)
          _item('Unrelated story number$i alpha$i beta$i', hoursAgo: 9 + i),
      ],
      'b': [
        _item('Flood closes Heathrow abattoir', hoursAgo: 2),
        _item('Why?'),
      ],
    };
    final top = topHeadlines(feeds, (u) => items[u]!, now: _now);
    expect(top, hasLength(5));
    expect(top.where((t) => t.contains('abattoir')), hasLength(1));
    expect(top, contains('Heathrow abattoir closes after flood.'));
    expect(top, contains('Why?'));
  });

  test('the feeds of every News tile, or of one topic, each once', () {
    DashboardWidgetConfig tile(String id) => DashboardWidgetConfig(
      id: id,
      type: 'news',
      x: 0,
      y: 0,
      width: 4,
      height: 4,
      options: {
        'sources': [
          {'url': 'https://a.example', 'topic': 'Tech'},
          {'url': 'https://b.example', 'topic': 'UK'},
        ],
      },
    );
    final tiles = [tile('1'), tile('2')];
    expect(newsFeeds(tiles), hasLength(2));
    expect(newsFeeds(tiles, about: 'tech').single.source.topic, 'Tech');
    expect(newsFeeds(const []), isEmpty);
  });
}
