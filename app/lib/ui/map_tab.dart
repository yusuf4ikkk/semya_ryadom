// =============================================================================
// map_tab.dart — раздел «Карта»: родные на карте, передача геолокации,
// карточка участника (WhatsApp, адрес, батарея, маршрут) и кнопка SOS
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/config.dart';
import '../core/models.dart';
import '../core/util.dart';
import '../services/device.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets.dart';

class MapTab extends StatefulWidget {
  const MapTab({super.key});

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> with AutomaticKeepAliveClientMixin {
  final _map = MapController();
  StreamSubscription<MapCmd>? _cmds;
  bool _ready = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cmds = AppScope.read(context).mapCmds.stream.listen(_onCmd);
  }

  @override
  void dispose() {
    _cmds?.cancel();
    super.dispose();
  }

  void _onCmd(MapCmd c) {
    if (!_ready) return;
    if (c.fit != null && c.fit!.length >= 2) {
      _map.fitCamera(CameraFit.coordinates(coordinates: c.fit!, padding: const EdgeInsets.fromLTRB(40, 200, 40, 360), maxZoom: 17));
    } else if (c.center != null) {
      _map.move(LatLng(c.center!.lat, c.center!.lng), c.zoom ?? _map.camera.zoom);
    }
  }

  /// Показать всех, кто делится местом
  void _fitAll(AppState s) {
    final pts = [for (final m in s.members.values.where((m) => m.active)) LatLng(m.lat!, m.lng!)];
    if (pts.length == 1) _map.move(pts.first, 15);
    if (pts.length > 1) _map.fitCamera(CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.fromLTRB(60, 220, 60, 160), maxZoom: 16));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = AppScope.of(context);
    final p = context.pal;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final active = s.members.values.where((m) => m.active).toList();
    final top = MediaQuery.paddingOf(context).top + 72;

    // Первый раз — показать всех на карте
    if (_ready && !s.fitted && active.isNotEmpty) {
      s.fitted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitAll(s));
    }

    final r = s.route;
    return Stack(children: [
      FlutterMap(
        mapController: _map,
        options: MapOptions(
          initialCenter: LatLng(s.mapCenter.lat, s.mapCenter.lng),
          initialZoom: s.mapZoom,
          onMapReady: () => setState(() => _ready = true),
          onPositionChanged: (cam, _) {
            s.mapCenter = (lat: cam.center.latitude, lng: cam.center.longitude);
            s.mapZoom = cam.zoom;
          },
        ),
        children: [
          TileLayer(
            urlTemplate: tileUrl,
            userAgentPackageName: 'kg.orunbekovy.orunbekovy',
            tileBuilder: dark ? darkModeTileBuilder : null, // тёмная карта в тёмной теме
          ),
          if (r?.points != null)
            PolylineLayer(polylines: [
              Polyline(
                points: r!.points!,
                strokeWidth: r.straight ? 4 : 6,
                color: r.straight ? Colors.grey : p.acc.withValues(alpha: .9),
                pattern: r.straight ? StrokePattern.dashed(segments: const [8, 8]) : const StrokePattern.solid(),
              ),
            ]),
          MarkerLayer(markers: [
            for (final m in active)
              Marker(
                point: LatLng(m.lat!, m.lng!),
                width: m.id == s.selected ? 54 : 46,
                height: m.id == s.selected ? 54 : 46,
                child: GestureDetector(
                  onTap: () => s.openMember(m.id),
                  child: Tooltip(
                    message: m.id == s.myId ? '${m.name} (вы)' : m.name,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: m.id == s.selected ? p.acc : Colors.white, width: 3),
                        boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 12, offset: Offset(0, 4))],
                      ),
                      child: Avatar(id: m.id, name: m.name, size: m.id == s.selected ? 48 : 40),
                    ),
                  ),
                ),
              ),
            if (s.ping != null)
              Marker(point: LatLng(s.ping!.lat!, s.ping!.lng!), width: 60, height: 60, child: _Ping(sos: s.ping!.type == 'sos')),
          ]),
          const SimpleAttributionWidget(source: Text('OpenStreetMap')),
        ],
      ),

      // Сверху: передача геолокации и плашки
      Positioned(
        left: 16,
        right: 16,
        top: top,
        child: Column(children: [
          if (s.sos != null) ...[
            _Banner(
              color: Palette.danger,
              icon: Icons.warning_amber_rounded,
              text: 'SOS от ${s.sos!.name} · ${hhmm(s.sos!.ts)}${s.sos!.hasPos ? ' — нажмите, чтобы показать' : ''}',
              onTap: () {
                final m = s.sos!;
                s.dismissSos();
                m.hasPos ? s.showOnMap(m) : s.setTab(1);
              },
            ),
            const SizedBox(height: 8),
          ],
          if (s.nearPairs.isNotEmpty) ...[
            _Banner(
              color: Palette.near,
              icon: Icons.people_alt_outlined,
              text: 'Рядом (ближе ${fmtDist(s.radius.toDouble())}): '
                  '${s.nearPairs.map((e) => '${e.$1.id == s.myId ? 'вы' : e.$1.name} и ${e.$2.id == s.myId ? 'вы' : e.$2.name}').join('; ')}',
            ),
            const SizedBox(height: 8),
          ],
          _ShareCard(s: s),
        ]),
      ),

      // Справа: SOS и «показать всех»
      Positioned(
        right: 16,
        top: top + 96 + (s.sos != null ? 60 : 0) + (s.nearPairs.isNotEmpty ? 60 : 0),
        child: Column(children: [
          _RoundButton(
            color: Palette.danger,
            onTap: () async {
              if (await confirm(context, 'Отправить SOS всей семье? Родные получат тревогу и ваше местоположение.', 'Отправить SOS')) {
                s.sendSOS();
              }
            },
            child: const Text('SOS', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 10),
          _RoundButton(color: p.glassHi, onTap: () => _fitAll(s), child: Icon(Icons.groups_outlined, color: p.acc)),
        ]),
      ),

      // Снизу: карточка выбранного участника
      if (s.selected != null && s.members[s.selected] != null)
        Positioned(
          left: 12,
          right: 12,
          bottom: MediaQuery.paddingOf(context).bottom + 92,
          child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: _MemberCard(m: s.members[s.selected]!))),
        ),
    ]);
  }
}

/// Карточка «Вы передаёте геолокацию»
class _ShareCard extends StatelessWidget {
  const _ShareCard({required this.s});
  final AppState s;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final on = s.sharing;
    final content = Row(children: [
      Icon(on ? Icons.sensors : Icons.location_off_outlined, color: on ? Colors.white : p.mute),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(on ? 'Вы передаёте геолокацию' : 'Геолокация не передаётся',
              style: TextStyle(fontWeight: FontWeight.w700, color: on ? Colors.white : p.ink)),
          Text(on ? 'Семья видит, где вы' : 'Нажмите, чтобы семья вас видела',
              style: TextStyle(fontSize: 13, color: on ? Colors.white70 : p.mute)),
        ]),
      ),
      const SizedBox(width: 8),
      SizedBox(
        width: 120,
        child: on
            ? Material(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: s.stopSharing,
                  child: const SizedBox(height: 46, child: Center(child: Text('Выключить', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)))),
                ),
              )
            : PrimaryButton(label: 'Включить', onPressed: s.startSharing),
      ),
    ]);
    return on
        ? Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(gradient: p.gradient, borderRadius: BorderRadius.circular(20)),
            child: content,
          )
        : Glass(radius: 20, strong: true, padding: const EdgeInsets.all(14), child: content);
  }
}

/// Карточка участника — как профиль в Telegram
class _MemberCard extends StatelessWidget {
  const _MemberCard({required this.m});
  final Member m;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final self = m.id == s.myId;
    final last = s.lastKnown[m.id];
    final from = s.myPos;
    final r = s.route?.id == m.id ? s.route : null;
    final car = r?.mode == 'car';
    final ll = last == null ? '' : '${last.p.lat.toStringAsFixed(6)},${last.p.lng.toStringAsFixed(6)}';

    Widget info(String value, String label, {VoidCallback? onTap, Color? color}) => InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value, style: TextStyle(fontWeight: FontWeight.w500, color: color)),
              Text(label, style: TextStyle(fontSize: 13, color: p.mute)),
            ]),
          ),
        );

    Widget act(IconData icon, String label, VoidCallback onTap, {bool on = false, Color? color}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Material(
              color: on ? p.sel : p.field,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: onTap,
                child: SizedBox(
                  height: 64,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(icon, color: on ? Colors.white : (color ?? p.acc)),
                    const SizedBox(height: 3),
                    Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: on ? Colors.white : (color ?? p.acc))),
                  ]),
                ),
              ),
            ),
          ),
        );

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .55),
      child: Glass(
        strong: true,
        padding: EdgeInsets.zero,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Avatar(id: m.id, name: m.name, size: 64, live: m.active),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(self ? '${m.name} (вы)' : m.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  Text(statusText(m), style: TextStyle(fontSize: 13, color: m.active ? p.acc : p.mute)),
                ]),
              ),
              IconButton(onPressed: s.closeMember, icon: const Icon(Icons.close), tooltip: 'Закрыть'),
            ]),
            if (!self) ...[
              const SizedBox(height: 12),
              Row(children: [
                if (m.phone.isNotEmpty) act(Icons.chat_outlined, 'WhatsApp', () => openExternal('https://wa.me/${m.phone}'), color: Palette.wa),
                act(Icons.forum_outlined, 'Чат', () => s.setTab(1)),
                if (last != null) ...[
                  act(Icons.directions_walk, 'Пешком', () => s.buildRoute('foot'), on: r != null && !car),
                  act(Icons.directions_car_outlined, 'На машине', () => s.buildRoute('car'), on: car),
                ],
              ]),
            ],
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                info(m.phone.isNotEmpty ? fmtPhone(m.phone) : (self ? 'не указан — добавьте в «Профиле»' : 'не указан'), 'WhatsApp',
                    color: m.phone.isNotEmpty ? p.acc : null,
                    onTap: m.phone.isNotEmpty && !self ? () => openExternal('https://wa.me/${m.phone}') : null),
                Divider(height: 1, color: p.line),
                info(
                  last == null
                      ? 'неизвестен — нет данных о местоположении'
                      : '${s.addrText(m.id)}${m.active ? '' : ' · последнее известное место, ${ago(last.ts)}'}',
                  'Адрес',
                ),
                if (last != null && from != null && !self) ...[
                  Divider(height: 1, color: p.line),
                  info('${fmtDist(dist(from, last.p))} по прямой', 'Расстояние'),
                ],
                if (batteryText(s, m) != null) ...[
                  Divider(height: 1, color: p.line),
                  info(batteryText(s, m)!, 'Батарея'),
                ],
              ]),
            ),
            if (r != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: p.soft, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Icon(car ? Icons.directions_car : Icons.directions_walk, color: p.acc),
                  const SizedBox(width: 10),
                  Expanded(child: Text(r.info, style: const TextStyle(fontWeight: FontWeight.w600))),
                ]),
              ),
            ],
            if (last != null && !self) ...[
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('Яндекс Карты'),
                    onPressed: () => openExternal('https://yandex.ru/maps/?rtext=~$ll&rtt=${car ? 'auto' : 'pd'}'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('Google Карты'),
                    onPressed: () => openExternal('https://www.google.com/maps/dir/?api=1&destination=$ll&travelmode=${car ? 'driving' : 'walking'}'),
                  ),
                ),
              ]),
              if (r != null) TextButton(onPressed: s.clearRoute, child: const Text('Убрать маршрут')),
            ],
          ]),
        ),
      ),
    );
  }
}

/// «обновлено 2 мин назад · точность ±10 м»
String statusText(Member m) {
  if (!m.sharing) return 'не делится местоположением';
  if (!m.active) return 'нет свежих данных · ${ago(m.ts)}';
  return 'обновлено ${ago(m.ts)}${m.acc != null ? ' · точность ±${m.acc} м' : ''}';
}

/// «54% · заряжается»
String? batteryText(AppState s, Member m) {
  final level = m.id == s.myId ? s.batLevel : m.bat;
  if (level == null) return null;
  final chg = m.id == s.myId ? s.batCharging : m.chg;
  return '$level%${chg ? ' · заряжается' : ''}';
}

class _Banner extends StatelessWidget {
  const _Banner({required this.color, required this.icon, required this.text, this.onTap});
  final Color color;
  final IconData icon;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: color,
        borderRadius: BorderRadius.circular(16),
        elevation: 6,
        shadowColor: color.withValues(alpha: .5),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Icon(icon, color: Colors.white),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
            ]),
          ),
        ),
      );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.color, required this.onTap, required this.child});
  final Color color;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
        color: color,
        shape: const CircleBorder(),
        elevation: 6,
        child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 54, height: 54, child: Center(child: child))),
      );
}

/// Пульсирующая метка «место из чата»
class _Ping extends StatefulWidget {
  const _Ping({required this.sos});
  final bool sos;

  @override
  State<_Ping> createState() => _PingState();
}

class _PingState extends State<_Ping> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.sos ? Palette.danger : context.pal.acc;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) => Stack(alignment: Alignment.center, children: [
        Container(
          width: 22 + 38 * _c.value,
          height: 22 + 38 * _c.value,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: .4 * (1 - _c.value))),
        ),
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color, border: Border.all(color: Colors.white, width: 3)),
        ),
      ]),
    );
  }
}
