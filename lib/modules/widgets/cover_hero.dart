import 'package:mangayomi/utils/platform_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shiori/shiori.dart';

typedef _Flight = ({Object tag, int? mangaId, ImageProvider? image});

_Flight? _tapped;

({Object tag, ImageProvider? image})? takeCoverFlight(int mangaId) {
  final flight = _tapped;
  if (flight == null || flight.mangaId != mangaId) return null;
  _tapped = null;
  return (tag: flight.tag, image: flight.image);
}

void aimCoverFlight(int mangaId) {
  if (_tapped case (:final tag, mangaId: null, :final image)) {
    _tapped = (tag: tag, mangaId: mangaId, image: image);
  }
}

class CoverFlightScope extends InheritedWidget {
  const CoverFlightScope({
    super.key,
    required this.flight,
    required super.child,
  });

  final ({Object tag, ImageProvider? image})? flight;

  static ({Object tag, ImageProvider? image})? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CoverFlightScope>()?.flight;

  @override
  bool updateShouldNotify(CoverFlightScope old) => flight != old.flight;
}

Widget coverShuttle(
  BuildContext flight,
  Animation<double> animation,
  HeroFlightDirection direction,
  BuildContext from,
  BuildContext to,
) => ((direction == HeroFlightDirection.push ? to : from).widget as Hero).child;

class CoverFlight extends StatefulWidget {
  const CoverFlight({
    super.key,
    this.mangaId,
    this.of,
    required this.image,
    this.onTv = false,
    required this.builder,
  });

  final int? mangaId;

  final Object? of;

  final ImageProvider? image;
  final bool onTv;

  final Widget Function(
    BuildContext context,
    Widget Function(Widget cover) fly,
    VoidCallback leaving,
  )
  builder;

  @override
  State<CoverFlight> createState() => _CoverFlightState();
}

class _CoverFlightState extends State<CoverFlight> {
  final _own = UniqueKey();

  Object get _tag => (_own, widget.of ?? widget.mangaId);

  @override
  Widget build(BuildContext context) {
    final flies = !ShioriMotion.reducedOf(context) && (widget.onTv || !isTv);
    return widget.builder(
      context,
      (cover) => flies
          ? Hero(
              tag: _tag,
              transitionOnUserGestures: true,
              flightShuttleBuilder: coverShuttle,
              child: cover,
            )
          : cover,
      () => _tapped = (tag: _tag, mangaId: widget.mangaId, image: widget.image),
    );
  }
}
