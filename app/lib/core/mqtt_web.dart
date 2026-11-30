import 'package:mqtt5_client/mqtt5_browser_client.dart';
import 'package:mqtt5_client/mqtt5_client.dart';

/// Веб-сборка: браузерный WebSocket-клиент
MqttClient makeMqttClient(String url, int port, String clientId) {
  final c = MqttBrowserClient.withPort(url, clientId, port);
  c.websocketProtocols = MqttConstants.protocolsSingleDefault;
  return c;
}
