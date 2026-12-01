// =============================================================================
// map_tab.dart — раздел «Карта»: родные на карте, места семьи, путь за сегодня,
// передача геолокации, карточка участника (WhatsApp, звонок, адрес, батарея,
// маршрут) и кнопка SOS. На широком экране карточка — справа.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/alerts.dart';
import '../core/config.dart';
import '../core/models.dart';
import '../core/keyring.dart';
import '../core/util.dart';
import '../services/device.dart';
import '../state/app_state.dart';
import 'always_on.dart';
import 'chats_tab.dart' show openConversation;
import 'theme.dart';
import 'widgets.dart';

/// Ширина, начиная с которой карточка участника открывается справа
const wideLayout = 900.0;

class MapTab extends StatefulWidget {
  const MapTab({super.key});

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab>
    with AutomaticKeepAliveClientMixin, HiddenTabCache {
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
      final wide = MediaQuery.sizeOf(context).width >= wideLayout;
      _map.fitCamera(
        CameraFit.coordinates(
          coordinates: c.fit!,
          padding: wide
              ? const EdgeInsets.fromLTRB(60, 200, 460, 140)
              : const EdgeInsets.fromLTRB(40, 200, 40, 380),
          maxZoom: 17,
        ),
      );
    } else if (c.center != null) {
      _map.move(
        LatLng(c.center!.lat, c.center!.lng),
        c.zoom ?? _map.camera.zoom,
      );
    }
  }

  /// Показать всех, кто делится местом
  void _fitAll(AppState s) {
    final pts = [
      for (final m in s.members.values.where((m) => m.active))
        LatLng(m.lat!, m.lng!),
    ];
    if (pts.isEmpty) {
      s.toast('Пока никто не делится местоположением');
    } else if (pts.length == 1) {
      _map.move(pts.first, 15);
    } else {
      _map.fitCamera(
        CameraFit.coordinates(
          coordinates: pts,
          padding: const EdgeInsets.fromLTRB(60, 220, 60, 160),
          maxZoom: 16,
        ),
      );
    }
  }

  /// Показать меня
  void _me(AppState s) {
    final p = s.myPos;
    if (p == null) {
      s.toast('Включите передачу геолокации — тогда карта покажет, где вы');
      return;
    }
    _map.move(
      LatLng(p.lat, p.lng),
      _map.camera.zoom < 15 ? 16 : _map.camera.zoom,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = AppScope.of(context);
    return cachedTab(0, s.tab, () => _build(context, s));
  }

  Widget _build(BuildContext context, AppState s) {
    final p = context.pal;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final active = s.members.values.where((m) => m.active).toList();
    final top = MediaQuery.paddingOf(context).top + 72;
    final wide = MediaQuery.sizeOf(context).width >= wideLayout;

    // Первый раз — показать всех на карте
    if (_ready && !s.fitted && active.isNotEmpty) {
      s.fitted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitAll(s));
    }

    final r = s.route;
    final trail = s.trailFor == null ? null : s.trails[s.trailFor];
    final sel = s.selected == null ? null : s.members[s.selected];

    return Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: LatLng(s.mapCenter.lat, s.mapCenter.lng),
            initialZoom: s.mapZoom,
            onMapReady: () => setState(() => _ready = true),
            onPositionChanged: (cam, _) {
              s.mapCenter = (
                lat: cam.center.latitude,
                lng: cam.center.longitude,
              );
              s.mapZoom = cam.zoom;
            },
          ),
          children: [
            // Слой карты: схема (OpenStreetMap), спутник или гибрид (снимок + подписи и дороги)
            if (s.mapStyle == 'scheme')
              TileLayer(
                urlTemplate: tileUrl,
                userAgentPackageName: 'kg.orunbekovy.orunbekovy',
                tileBuilder: dark
                    ? darkModeTileBuilder
                    : null, // тёмная карта в тёмной теме
                keepBuffer: 3,
              )
            else ...[
              TileLayer(
                urlTemplate: satUrl,
                userAgentPackageName: 'kg.orunbekovy.orunbekovy',
                keepBuffer: 3,
                maxNativeZoom: 19,
              ),
              if (s.mapStyle == 'hybrid') ...[
                TileLayer(
                  urlTemplate: roadsUrl,
                  userAgentPackageName: 'kg.orunbekovy.orunbekovy',
                  keepBuffer: 3,
                ),
                TileLayer(
                  urlTemplate: labelsUrl,
                  userAgentPackageName: 'kg.orunbekovy.orunbekovy',
                  keepBuffer: 3,
                ),
              ],
            ],
            // Места семьи — круги
            if (s.places.isNotEmpty)
              CircleLayer(
                circles: [
                  for (final pl in s.places.values)
                    CircleMarker(
                      point: LatLng(pl.lat, pl.lng),
                      radius: pl.r.toDouble(),
                      useRadiusInMeter: true,
                      color: p.acc.withValues(alpha: .10),
                      borderColor: p.acc.withValues(alpha: .7),
                      borderStrokeWidth: 2,
                    ),
                ],
              ),
            // Путь за сегодня
            if (trail != null && trail.length >= 2)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: [for (final t in trail) LatLng(t.lat, t.lng)],
                    strokeWidth: 4,
                    color: avatarColors[colorIdx(s.trailFor!)][1].withValues(
                      alpha: .85,
                    ),
                    pattern: StrokePattern.dotted(spacingFactor: 1.6),
                  ),
                ],
              ),
            // Маршрут
            if (r?.points != null)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: r!.points!,
                    strokeWidth: r.straight ? 4 : 6,
                    color: r.straight
                        ? Colors.grey
                        : p.acc.withValues(alpha: .9),
                    pattern: r.straight
                        ? StrokePattern.dashed(segments: const [8, 8])
                        : const StrokePattern.solid(),
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                for (final pl in s.places.values)
                  Marker(
                    point: LatLng(pl.lat, pl.lng),
                    width: 120,
                    height: 28,
                    child: Center(
                      child: _Pill(icon: Icons.place, text: pl.name),
                    ),
                  ),
                for (final m in active) _memberMarker(context, s, m),
                if (s.ping != null)
                  Marker(
                    point: LatLng(s.ping!.lat!, s.ping!.lng!),
                    width: 60,
                    height: 60,
                    child: _Ping(sos: s.ping!.type == 'sos'),
                  ),
              ],
            ),
            SimpleAttributionWidget(
              source: Text(
                s.mapStyle == 'scheme'
                    ? 'OpenStreetMap'
                    : 'Esri, Maxar, OpenStreetMap',
              ),
            ),
          ],
        ),

        // Сверху: плашки и передача геолокации
        Positioned(
          left: 16,
          right: wide ? null : 16,
          width: wide ? 420 : null,
          top: top,
          child: Column(
            children: [
              if (s.sos != null) ...[
                _Banner(
                  color: Palette.danger,
                  icon: Icons.warning_amber_rounded,
                  text:
                      'SOS от ${s.sos!.name} · ${hhmm(s.sos!.ts)}${s.sos!.hasPos ? ' — нажмите, чтобы показать' : ''}',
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
                  text:
                      'Рядом (ближе ${fmtDist(s.radius.toDouble())}): '
                      '${s.nearPairs.map((e) => '${e.$1.id == s.myId ? 'вы' : e.$1.name} и ${e.$2.id == s.myId ? 'вы' : e.$2.name}').join('; ')}',
                ),
                const SizedBox(height: 8),
              ],
              if (s.places.isNotEmpty && s.route?.place == null) ...[
                SizedBox(
                  height: 38,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final pl in s.places.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Glass(
                            blur: true,
                            radius: 19,
                            padding: EdgeInsets.zero,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(19),
                              onTap: () => s.routeToPlace(pl),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.directions_rounded,
                                      size: 18,
                                      color: p.acc,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      'До «${pl.name}»',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: p.ink,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        // Справа: SOS, показать всех, где я
        Positioned(
          right: 16,
          top:
              top +
              (wide
                  ? 0
                  : (s.sos != null ? 60 : 0) +
                        (s.nearPairs.isNotEmpty ? 60 : 0) +
                        (s.places.isNotEmpty && s.route?.place == null
                            ? 46
                            : 0)),
          child: AnimatedSlide(
            duration: const Duration(milliseconds: 250),
            offset: wide && sel != null
                ? const Offset(-8.2, 0)
                : Offset.zero, // на широком экране — левее карточки
            child: Column(
              children: [
                _ShareButton(
                  s: s,
                ), // передача геолокации: зелёная — идёт, серая — выключена
                const SizedBox(height: 10),
                _RoundButton(
                  color: Palette.danger,
                  tip: 'SOS',
                  onTap: () async {
                    if (await confirm(
                      context,
                      'Отправить SOS всей семье? Родные получат тревогу и ваше местоположение.',
                      'Отправить SOS',
                    )) {
                      s.sendSOS();
                    }
                  },
                  child: const Text(
                    'SOS',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                _RoundButton(
                  color: p.glass,
                  tip: 'Показать всех',
                  onTap: () => _fitAll(s),
                  child: Icon(Icons.groups_outlined, color: p.acc),
                ),
                const SizedBox(height: 10),
                _RoundButton(
                  color: p.glass,
                  tip: 'Где я',
                  onTap: () => _me(s),
                  child: Icon(Icons.my_location, color: p.acc),
                ),
                const SizedBox(height: 10),
                _RoundButton(
                  color: p.glass,
                  tip: 'Вид карты',
                  onTap: () => _layers(context, s),
                  child: Icon(Icons.layers_outlined, color: p.acc),
                ),
              ],
            ),
          ),
        ),

        // Маршрут до места («до работы»)
        if (s.route?.place != null && sel == null)
          Positioned(
            left: 12,
            right: 12,
            bottom: MediaQuery.paddingOf(context).bottom + 92,
            child: Narrow(max: 560, child: _PlaceRouteCard(r: s.route!)),
          ),

        // Карточка выбранного участника: снизу (телефон) или справа (широкий экран)
        if (sel != null)
          wide
              ? Positioned(
                  right: 16,
                  top: top,
                  bottom: MediaQuery.paddingOf(context).bottom + 96,
                  width: 400,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: _MemberCard(m: sel, maxHeight: double.infinity),
                  ),
                )
              : Positioned(
                  left: 12,
                  right: 12,
                  bottom: MediaQuery.paddingOf(context).bottom + 92,
                  child: Narrow(
                    max: 560,
                    child: _MemberCard(
                      m: sel,
                      maxHeight: MediaQuery.sizeOf(context).height * .55,
                    ),
                  ),
                ),
      ],
    );
  }

  /// Выбор вида карты
  Future<void> _layers(BuildContext context, AppState s) async {
    await showModalBottomSheet(
      context: context,
      builder: (c) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Вид карты',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final (key, label, icon) in const [
                  ('scheme', 'Схема', Icons.map_outlined),
                  ('sat', 'Спутник', Icons.satellite_alt_outlined),
                  ('hybrid', 'Гибрид', Icons.layers_outlined),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Material(
                        color: s.mapStyle == key ? c.pal.soft2 : c.pal.field,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            s.setMapStyle(key);
                            Navigator.pop(c);
                          },
                          child: Container(
                            height: 84,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: s.mapStyle == key
                                    ? c.pal.acc
                                    : Colors.transparent,
                                width: 1.5,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(icon, color: c.pal.acc, size: 28),
                                const SizedBox(height: 6),
                                Text(
                                  label,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Marker _memberMarker(BuildContext context, AppState s, Member m) {
    final p = context.pal;
    final isSel = m.id == s.selected;
    final size = isSel ? 48.0 : 40.0;
    return Marker(
      point: LatLng(m.lat!, m.lng!),
      width: 90,
      height: size + 28,
      alignment: const Alignment(
        0,
        -.32,
      ), // точка — центр аватарки, подпись ниже
      child: GestureDetector(
        onTap: () => s.openMember(m.id),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSel ? p.acc : Colors.white,
                  width: 3,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x55000000),
                    blurRadius: 10,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: Avatar(id: m.id, name: m.name, size: size),
            ),
            const SizedBox(height: 3),
            _Pill(text: m.id == s.myId ? 'Вы' : m.name, small: true),
          ],
        ),
      ),
    );
  }
}

/// Подпись-«таблетка» на карте
class _Pill extends StatelessWidget {
  const _Pill({required this.text, this.icon, this.small = false});
  final String text;
  final IconData? icon;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: small ? 7 : 9,
        vertical: small ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: p.glass,
        borderRadius: BorderRadius.circular(99),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: p.acc),
            const SizedBox(width: 3),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: small ? 11.5 : 12.5,
                fontWeight: FontWeight.w600,
                color: p.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Карточка участника — как профиль в Telegram
class _MemberCard extends StatelessWidget {
  const _MemberCard({required this.m, required this.maxHeight});
  final Member m;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final self = m.id == s.myId;
    final last = s.lastKnown[m.id];
    final from = s.myPos;
    final r = s.route?.id == m.id ? s.route : null;
    final car = r?.mode == 'car';
    final ll = last == null
        ? ''
        : '${last.p.lat.toStringAsFixed(6)},${last.p.lng.toStringAsFixed(6)}';
    final trail = s.trails[m.id] ?? const <TrailPt>[];
    final speed = s.speedKmh(m.id);
    final place = m.active ? s.placeOf(m) : null;

    Widget info(
      String value,
      String label, {
      VoidCallback? onTap,
      Color? color,
    }) => InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: TextStyle(fontWeight: FontWeight.w500, color: color),
            ),
            Text(label, style: TextStyle(fontSize: 13, color: p.mute)),
          ],
        ),
      ),
    );

    Widget act(
      IconData icon,
      String label,
      VoidCallback onTap, {
      bool on = false,
      Color? color,
    }) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Material(
          color: on ? p.sel : p.field,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: SizedBox(
              height: 62,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: on ? Colors.white : (color ?? p.acc)),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: on ? Colors.white : (color ?? p.acc),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    // Подзаголовок: «сейчас: Дом» / «в пути · 34 км/ч» / статус обновления
    final subtitle = place != null
        ? 'сейчас: ${place.name} · ${ago(m.ts)}'
        : speed != null
        ? 'в пути · ${speed.round()} км/ч · ${ago(m.ts)}'
        : statusText(m);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Glass(
        blur: true,
        padding: EdgeInsets.zero,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Avatar(id: m.id, name: m.name, size: 64, live: m.active),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          self ? '${m.name} (вы)' : m.name,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Row(
                          children: [
                            if (place != null || speed != null) ...[
                              Icon(
                                place != null
                                    ? Icons.place
                                    : Icons.directions_run,
                                size: 15,
                                color: p.acc,
                              ),
                              const SizedBox(width: 3),
                            ],
                            Flexible(
                              child: Text(
                                subtitle,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: m.active ? p.acc : p.mute,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: s.closeMember,
                    icon: const Icon(Icons.close),
                    tooltip: 'Закрыть',
                  ),
                ],
              ),
              if (!self) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (m.phone.isNotEmpty)
                      act(
                        Icons.chat_outlined,
                        'WhatsApp',
                        () => openExternal('https://wa.me/${m.phone}'),
                        color: Palette.wa,
                      ),
                    if (m.phone.isNotEmpty)
                      act(
                        Icons.call_outlined,
                        'Позвонить',
                        () => openExternal('tel:+${m.phone}'),
                        color: Palette.ok,
                      ),
                    act(
                      Icons.forum_outlined,
                      'Чат',
                      () => openConversation(
                        context,
                        s.canWrite(Keyring.dmConv(s.myId, m.id))
                            ? Keyring.dmConv(s.myId, m.id)
                            : 'F',
                      ),
                    ),
                  ],
                ),
              ],
              if (last != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (!self)
                      act(
                        Icons.directions_walk,
                        'Пешком',
                        () => s.buildRoute('foot'),
                        on: r != null && !car,
                      ),
                    if (!self)
                      act(
                        Icons.directions_car_outlined,
                        'На машине',
                        () => s.buildRoute('car'),
                        on: car,
                      ),
                    act(
                      Icons.timeline,
                      'Путь сегодня',
                      () => s.toggleTrail(m.id),
                      on: s.trailFor == m.id,
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: p.field,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    info(
                      m.phone.isNotEmpty
                          ? fmtPhone(m.phone)
                          : (self
                                ? 'не указан — добавьте в «Профиле»'
                                : 'не указан'),
                      'WhatsApp',
                      color: m.phone.isNotEmpty ? p.acc : null,
                      onTap: m.phone.isNotEmpty && !self
                          ? () => openExternal('https://wa.me/${m.phone}')
                          : null,
                    ),
                    Divider(height: 1, color: p.line),
                    info(
                      last == null
                          ? 'неизвестен — нет данных о местоположении'
                          : '${s.addrText(m.id)}${m.active ? '' : ' · последнее известное место, ${ago(last.ts)}'}',
                      'Адрес',
                    ),
                    if (last != null && from != null && !self) ...[
                      Divider(height: 1, color: p.line),
                      info(
                        '${fmtDist(dist(from, last.p))} по прямой',
                        'Расстояние',
                      ),
                    ],
                    if (trail.length >= 2) ...[
                      Divider(height: 1, color: p.line),
                      info(fmtDist(trailLength(trail)), 'Пройдено сегодня'),
                    ],
                    if (batteryText(s, m) != null) ...[
                      Divider(height: 1, color: p.line),
                      info(
                        batteryText(s, m)!,
                        'Батарея',
                        color: (m.bat ?? 100) <= 15 && !m.chg
                            ? Palette.danger
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
              if (r != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.soft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        car ? Icons.directions_car : Icons.directions_walk,
                        color: p.acc,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          r.info,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (last != null && !self) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: const Text('Яндекс Карты'),
                        onPressed: () => openExternal(
                          'https://yandex.ru/maps/?rtext=~$ll&rtt=${car ? 'auto' : 'pd'}',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: const Text('Google Карты'),
                        onPressed: () => openExternal(
                          'https://www.google.com/maps/dir/?api=1&destination=$ll&travelmode=${car ? 'driving' : 'walking'}',
                        ),
                      ),
                    ),
                  ],
                ),
                if (r != null)
                  TextButton(
                    onPressed: s.clearRoute,
                    child: const Text('Убрать маршрут'),
                  ),
              ],
            ],
          ),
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
  const _Banner({
    required this.color,
    required this.icon,
    required this.text,
    this.onTap,
  });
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
        child: Row(
          children: [
            Icon(icon, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.color,
    required this.onTap,
    required this.child,
    required this.tip,
  });
  final Color color;
  final VoidCallback onTap;
  final Widget child;
  final String tip;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: Material(
      color: color,
      shape: const CircleBorder(),
      elevation: 6,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(width: 52, height: 52, child: Center(child: child)),
      ),
    ),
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
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.sos ? Palette.danger : context.pal.acc;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 22 + 38 * _c.value,
              height: 22 + 38 * _c.value,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: .4 * (1 - _c.value)),
              ),
            ),
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                border: Border.all(color: Colors.white, width: 3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Карточка «Маршрут до места»: время в пути, пешком / на машине, Яндекс / Google
class _PlaceRouteCard extends StatelessWidget {
  const _PlaceRouteCard({required this.r});
  final RouteState r;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = context.pal;
    final pl = r.place!;
    final car = r.mode == 'car';
    final ll = '${pl.lat.toStringAsFixed(6)},${pl.lng.toStringAsFixed(6)}';
    Widget mode(String m, IconData icon, String label) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Material(
          color: r.mode == m ? p.acc : p.field,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => s.routeToPlace(pl, m),
            child: SizedBox(
              height: 44,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 20,
                    color: r.mode == m ? Colors.white : p.acc,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: r.mode == m ? Colors.white : p.acc,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Glass(
      blur: true,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: p.soft2,
                child: Icon(Icons.flag_rounded, color: p.acc),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'До «${pl.name}»',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      r.info,
                      style: TextStyle(color: p.mute, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: s.clearRoute,
                icon: const Icon(Icons.close),
                tooltip: 'Убрать маршрут',
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              mode('foot', Icons.directions_walk, 'Пешком'),
              mode('car', Icons.directions_car_outlined, 'На машине'),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('Яндекс Карты'),
                  onPressed: () => openExternal(
                    'https://yandex.ru/maps/?rtext=~$ll&rtt=${car ? 'auto' : 'pd'}',
                  ),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('Google Карты'),
                  onPressed: () => openExternal(
                    'https://www.google.com/maps/dir/?api=1&destination=$ll&travelmode=${car ? 'driving' : 'walking'}',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Кнопка передачи геолокации на карте (вместо большой плашки):
/// зелёная с «волнами» — семья видит, где вы; серая — передача выключена
class _ShareButton extends StatefulWidget {
  const _ShareButton({required this.s});
  final AppState s;

  @override
  State<_ShareButton> createState() => _ShareButtonState();
}

class _ShareButtonState extends State<_ShareButton>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s, p = context.pal, on = s.sharing;
    if (on && !_c.isAnimating) _c.repeat();
    if (!on && _c.isAnimating) _c.stop();
    return Tooltip(
      message: on
          ? 'Вы передаёте геолокацию — нажмите, чтобы выключить'
          : 'Включить передачу геолокации',
      child: SizedBox(
        width: 52,
        height: 52,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            if (on)
              AnimatedBuilder(
                animation: _c,
                builder: (_, _) => Container(
                  width: 52 + 22 * _c.value,
                  height: 52 + 22 * _c.value,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Palette.ok.withValues(alpha: .35 * (1 - _c.value)),
                  ),
                ),
              ),
            Material(
              color: on ? Palette.ok : p.glass,
              shape: const CircleBorder(),
              elevation: 6,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () async {
                  if (!on) {
                    await s.startSharing();
                    if (s.sharing && context.mounted) await offerAlwaysOn(context);
                    return;
                  }
                  if (await confirm(
                    context,
                    'Выключить передачу геолокации? Семья перестанет видеть, где вы.',
                    'Выключить',
                  )) {
                    s.stopSharing();
                  }
                },
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: Icon(
                    on ? Icons.sensors_rounded : Icons.location_off_outlined,
                    color: on ? Colors.white : p.mute,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
