import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:bitcoin_checker/core/config.dart';
import 'package:bitcoin_checker/core/services/auth_service.dart';
import 'package:bitcoin_checker/core/utils/app_lifecycle_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const widgetChannel = MethodChannel('com.example.bitcoin_checker/widget');
  const lifecycleChannel = MethodChannel('com.example.bitcoin_checker/app_lifecycle');

  tearDown(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(widgetChannel, null);
    messenger.setMockMethodCallHandler(lifecycleChannel, null);
  });

  test('launchTelegramExternalUri opens native openTelegramBot with bot & login start param first', () async {
    final calls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(widgetChannel, (call) async {
      calls.add(call);
      if (call.method == 'openTelegramBot') return true;
      return false;
    });

    var urlLauncherCalls = 0;
    final ok = await launchTelegramExternalUri(
      Uri.parse('https://t.me/ANIPriceAlert_bot?start=login_abc123'),
      urlLauncherOverride: (uri, {LaunchMode mode = LaunchMode.platformDefault}) async {
        urlLauncherCalls++;
        return true;
      },
    );

    expect(ok, isTrue);
    expect(urlLauncherCalls, 0);
    expect(calls, hasLength(1));
    expect(calls.first.method, 'openTelegramBot');
    expect(calls.first.arguments, {
      'bot': 'ANIPriceAlert_bot',
      'start': 'login_abc123',
    });
  });

  test('launchTelegramExternalUri tries tg://resolve before https default browser when native channel is unavailable', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(widgetChannel, (_) async => false);
    messenger.setMockMethodCallHandler(lifecycleChannel, (_) async => false);

    final launchedUris = <Uri>[];
    final ok = await launchTelegramExternalUri(
      Uri.parse('https://t.me/ANIPriceAlert_bot?start=login_xyz789'),
      urlLauncherOverride: (uri, {LaunchMode mode = LaunchMode.platformDefault}) async {
        launchedUris.add(uri);
        if (uri.scheme == 'tg') return false; // simulate Telegram not installed
        return true; // fallback opens default browser with https link
      },
    );

    expect(ok, isTrue);
    expect(launchedUris, hasLength(2));
    expect(launchedUris.first.scheme, 'tg');
    expect(launchedUris.first.host, 'resolve');
    expect(launchedUris.first.queryParameters['domain'], 'ANIPriceAlert_bot');
    expect(launchedUris.first.queryParameters['start'], 'login_xyz789');
    expect(launchedUris.last.toString(), 'https://t.me/ANIPriceAlert_bot?start=login_xyz789');
  });

  test('AppLifecycleHelper.openTelegramBot omits start when null and includes it when provided', () async {
    final calls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(widgetChannel, (call) async {
      calls.add(call);
      return true;
    });

    await AppLifecycleHelper.openTelegramBot(bot: '@ANIPriceAlert_bot');
    await AppLifecycleHelper.openTelegramBot(
      bot: '@ANIPriceAlert_bot',
      startParam: 'login_token_1',
    );

    expect(calls, hasLength(2));
    expect(calls[0].arguments, {'bot': 'ANIPriceAlert_bot'});
    expect(calls[1].arguments, {'bot': 'ANIPriceAlert_bot', 'start': 'login_token_1'});
  });

  test('AppConfig.buildTelegramBotUrl builds canonical t.me/ANIPriceAlert_bot links', () {
    expect(AppConfig.telegramBotDomain, 'ANIPriceAlert_bot');
    expect(AppConfig.telegramBotUsername, '@ANIPriceAlert_bot');
    expect(AppConfig.telegramBotUrl, 'https://t.me/ANIPriceAlert_bot');
    expect(AppConfig.buildTelegramBotUrl(), 'https://t.me/ANIPriceAlert_bot');
    expect(
      AppConfig.buildTelegramBotUrl(startParam: 'login_abc 123'),
      'https://t.me/ANIPriceAlert_bot?start=login_abc+123',
    );
    expect(AppLifecycleHelper.telegramBotUrl, 'https://t.me/ANIPriceAlert_bot');
  });
}
