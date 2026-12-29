import 'dart:convert';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

import '../models/reading.dart';

class MqttService {
  static const String host = 'test.mosquitto.org';
  static const int port = 1883;
  static const String topic = 'smartbr/readings';

  MqttServerClient? _client;

  Function(Reading)? onReading;
  Function(String)? onStatus;

  bool get isConnected =>
      _client?.connectionStatus?.state ==
      MqttConnectionState.connected;

  Future<void> connect() async {
    onStatus?.call('Connecting...');

    final client = MqttServerClient.withPort(
      host,
      'smartbr_${DateTime.now().millisecondsSinceEpoch}',
      port,
    );

    _client = client;
    var failed = false;

    client.logging(on: false);
    client.keepAlivePeriod = 30;
    client.autoReconnect = true;

    client.onConnected = () {
      onStatus?.call('Connected');
      client.subscribe(topic, MqttQos.atLeastOnce);
    };

    client.onDisconnected = () {
      if (_client == client && !failed) onStatus?.call('Disconnected');
    };

    client.onAutoReconnect = () {
      onStatus?.call('Reconnecting...');
    };

    client.onAutoReconnected = () {
      onStatus?.call('Connected again');
      client.subscribe(topic, MqttQos.atLeastOnce);
    };

    client.connectionMessage = MqttConnectMessage()
        .withClientIdentifier(client.clientIdentifier)
        .startClean();

    try {
      await client.connect();

      if (client.connectionStatus?.state !=
          MqttConnectionState.connected) {
        failed = true;
        onStatus?.call('Connection failed');
        client.disconnect();
        return;
      }

      client.updates?.listen((messages) {
        for (final message in messages) {
          final received = message.payload;

          if (received is MqttPublishMessage) {
            final payload = MqttPublishPayload.bytesToStringAsString(
              received.payload.message,
            );

            _handleMessage(payload);
          }
        }
      });
    } catch (e) {
      failed = true;
      onStatus?.call('Connection error: $e');
      client.disconnect();
    }
  }

  void _handleMessage(String payload) {
    try {
      final decoded = jsonDecode(payload);

      if (decoded is Map<String, dynamic>) {
        final reading = Reading.tryParse(decoded);
        if (reading != null) onReading?.call(reading);
      }
    } catch (e) {
      onStatus?.call('Invalid data received');
    }
  }

  void disconnect() {
    _client?.disconnect();
    _client = null;
    onStatus?.call('Disconnected');
  }
}
