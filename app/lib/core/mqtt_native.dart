import 'package:mqtt5_client/mqtt5_client.dart';
import 'package:mqtt5_client/mqtt5_server_client.dart';

/// Android: MQTT через защищённый WebSocket (те же адреса, что у сайта)
MqttClient makeMqttClient(String url, int port, String clientId) {
  final c = MqttServerClient.withPort(url, clientId, port);
  c.useWebSocket = true;
  c.websocketProtocols = MqttConstants.protocolsSingleDefault;
  return c;
}
