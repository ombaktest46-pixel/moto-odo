import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';

/// Jenis Geometri MVT (Mapbox Vector Tile Spec v2.1)
enum MvtGeomType {
  unknown,
  point,
  lineString,
  polygon,
}

/// Satu fitur vektor hasil decode MVT dalam koordinat lokal tile (0.0 .. 1.0)
@immutable
class MvtFeature {
  const MvtFeature({
    required this.type,
    required this.rings,
    this.classTag = '',
    this.renderHeight = 0.0,
  });

  final MvtGeomType type;

  /// Daftar polyline atau ring poligon dalam koordinat lokal tile (0.0 .. 1.0)
  final List<List<OffsetLike>> rings;
  final String classTag;
  final double renderHeight;
}

@immutable
class OffsetLike {
  const OffsetLike(this.dx, this.dy);
  final double dx;
  final double dy;
}

/// Hasil decode satu ubin vektor OpenFreeMap (.pbf) yang siap dirender dengan tema GTA VI
/// tanpa satu pun layer teks/label (`symbol` layers diabaikan 100%).
@immutable
class DecodedVectorTile {
  const DecodedVectorTile({
    this.waterPolygons = const <List<List<OffsetLike>>>[],
    this.parkPolygons = const <List<List<OffsetLike>>>[],
    this.buildings = const <MvtFeature>[],
    this.minorRoads = const <List<OffsetLike>>[],
    this.majorRoads = const <List<OffsetLike>>[],
    this.highwayRoads = const <List<OffsetLike>>[],
  });

  final List<List<List<OffsetLike>>> waterPolygons;
  final List<List<List<OffsetLike>>> parkPolygons;
  final List<MvtFeature> buildings;
  final List<List<OffsetLike>> minorRoads;
  final List<List<OffsetLike>> majorRoads;
  final List<List<OffsetLike>> highwayRoads;

  bool get isEmpty =>
      waterPolygons.isEmpty &&
      parkPolygons.isEmpty &&
      buildings.isEmpty &&
      minorRoads.isEmpty &&
      majorRoads.isEmpty &&
      highwayRoads.isEmpty;
}

/// Decoder Protobuf Ringan untuk Mapbox Vector Tile (MVT / OpenMapTiles Schema)
/// Mengambil layer `water`, `landuse`/`park`/`landcover`, `building`, dan `transportation`,
/// serta membuang seluruh layer `place`, `transportation_name`, `poi`, `water_name`
/// sehingga peta vektor 100% bebas teks/label bertabrakan.
class MvtBinaryDecoder {
  MvtBinaryDecoder._();

  static DecodedVectorTile decode(Uint8List bytes) {
    final List<List<List<OffsetLike>>> water = <List<List<OffsetLike>>>[];
    final List<List<List<OffsetLike>>> parks = <List<List<OffsetLike>>>[];
    final List<MvtFeature> buildings = <MvtFeature>[];
    final List<List<OffsetLike>> minorRoads = <List<OffsetLike>>[];
    final List<List<OffsetLike>> majorRoads = <List<OffsetLike>>[];
    final List<List<OffsetLike>> highwayRoads = <List<OffsetLike>>[];

    final _ProtoReader root = _ProtoReader(bytes, 0, bytes.length);
    while (!root.isAtEnd) {
      final int tag = root.readVarint();
      final int fieldNum = tag >> 3;
      final int wireType = tag & 0x07;
      if (fieldNum == 3 && wireType == 2) {
        final int len = root.readVarint();
        final int end = root.pos + len;
        if (end <= root.limit) {
          _decodeLayer(
            _ProtoReader(bytes, root.pos, end),
            water: water,
            parks: parks,
            buildings: buildings,
            minorRoads: minorRoads,
            majorRoads: majorRoads,
            highwayRoads: highwayRoads,
          );
        }
        root.pos = end;
      } else {
        root.skipField(wireType);
      }
    }

    return DecodedVectorTile(
      waterPolygons: water,
      parkPolygons: parks,
      buildings: buildings,
      minorRoads: minorRoads,
      majorRoads: majorRoads,
      highwayRoads: highwayRoads,
    );
  }

  static void _decodeLayer(
    _ProtoReader r, {
    required List<List<List<OffsetLike>>> water,
    required List<List<List<OffsetLike>>> parks,
    required List<MvtFeature> buildings,
    required List<List<OffsetLike>> minorRoads,
    required List<List<OffsetLike>> majorRoads,
    required List<List<OffsetLike>> highwayRoads,
  }) {
    String layerName = '';
    int extent = 4096;
    final List<_ProtoSlice> rawFeatures = <_ProtoSlice>[];
    final List<String> keys = <String>[];
    final List<Object?> values = <Object?>[];

    while (!r.isAtEnd) {
      final int tag = r.readVarint();
      final int fieldNum = tag >> 3;
      final int wireType = tag & 0x07;

      if (fieldNum == 1 && wireType == 2) {
        layerName = r.readString();
      } else if (fieldNum == 2 && wireType == 2) {
        final int len = r.readVarint();
        rawFeatures.add(_ProtoSlice(r.pos, r.pos + len));
        r.pos += len;
      } else if (fieldNum == 3 && wireType == 2) {
        keys.add(r.readString());
      } else if (fieldNum == 4 && wireType == 2) {
        final int len = r.readVarint();
        final int end = r.pos + len;
        values.add(_decodeValue(_ProtoReader(r.bytes, r.pos, end)));
        r.pos = end;
      } else if (fieldNum == 5 && wireType == 0) {
        extent = r.readVarint();
      } else {
        r.skipField(wireType);
      }
    }

    if (extent <= 0) extent = 4096;
    final double invExtent = 1.0 / extent.toDouble();

    // Abaikan semua layer label/teks/simbol agar bersih ala GTA VI
    if (layerName != 'water' &&
        layerName != 'landuse' &&
        layerName != 'park' &&
        layerName != 'landcover' &&
        layerName != 'building' &&
        layerName != 'transportation') {
      return;
    }

    int? classKeyIdx;
    int? heightKeyIdx;
    for (int i = 0; i < keys.length; i++) {
      if (keys[i] == 'class') classKeyIdx = i;
      if (keys[i] == 'render_height' || keys[i] == 'height') heightKeyIdx = i;
    }

    for (final _ProtoSlice slice in rawFeatures) {
      _decodeFeature(
        _ProtoReader(r.bytes, slice.start, slice.end),
        layerName: layerName,
        invExtent: invExtent,
        classKeyIdx: classKeyIdx,
        heightKeyIdx: heightKeyIdx,
        values: values,
        water: water,
        parks: parks,
        buildings: buildings,
        minorRoads: minorRoads,
        majorRoads: majorRoads,
        highwayRoads: highwayRoads,
      );
    }
  }

  static Object? _decodeValue(_ProtoReader r) {
    Object? result;
    while (!r.isAtEnd) {
      final int tag = r.readVarint();
      final int fieldNum = tag >> 3;
      final int wireType = tag & 0x07;
      if (fieldNum == 1 && wireType == 2) {
        result = r.readString();
      } else if (fieldNum == 2 && wireType == 5) {
        result = r.readFloat32();
      } else if (fieldNum == 3 && wireType == 1) {
        result = r.readFloat64();
      } else if ((fieldNum == 4 || fieldNum == 5) && wireType == 0) {
        result = r.readVarint().toDouble();
      } else if (fieldNum == 6 && wireType == 0) {
        final int v = r.readVarint();
        result = ((v >> 1) ^ -(v & 1)).toDouble();
      } else {
        r.skipField(wireType);
      }
    }
    return result;
  }

  static void _decodeFeature(
    _ProtoReader r, {
    required String layerName,
    required double invExtent,
    required int? classKeyIdx,
    required int? heightKeyIdx,
    required List<Object?> values,
    required List<List<List<OffsetLike>>> water,
    required List<List<List<OffsetLike>>> parks,
    required List<MvtFeature> buildings,
    required List<List<OffsetLike>> minorRoads,
    required List<List<OffsetLike>> majorRoads,
    required List<List<OffsetLike>> highwayRoads,
  }) {
    int geomTypeInt = 0;
    List<int>? tags;
    List<int>? geomCmds;

    while (!r.isAtEnd) {
      final int tag = r.readVarint();
      final int fieldNum = tag >> 3;
      final int wireType = tag & 0x07;

      if (fieldNum == 2 && wireType == 2) {
        tags = r.readPackedVarints();
      } else if (fieldNum == 3 && wireType == 0) {
        geomTypeInt = r.readVarint();
      } else if (fieldNum == 4 && wireType == 2) {
        geomCmds = r.readPackedVarints();
      } else {
        r.skipField(wireType);
      }
    }

    if (geomCmds == null || geomCmds.isEmpty) return;

    final MvtGeomType geomType = switch (geomTypeInt) {
      1 => MvtGeomType.point,
      2 => MvtGeomType.lineString,
      3 => MvtGeomType.polygon,
      _ => MvtGeomType.unknown,
    };

    if (geomType != MvtGeomType.lineString &&
        geomType != MvtGeomType.polygon) {
      return;
    }

    String classTag = '';
    double renderHeight = 8.0;
    if (tags != null && tags.length >= 2) {
      for (int i = 0; i + 1 < tags.length; i += 2) {
        final int kIdx = tags[i];
        final int vIdx = tags[i + 1];
        if (vIdx < 0 || vIdx >= values.length) continue;
        if (kIdx == classKeyIdx) {
          final Object? val = values[vIdx];
          if (val is String) classTag = val;
        } else if (kIdx == heightKeyIdx) {
          final Object? val = values[vIdx];
          if (val is num) renderHeight = val.toDouble().clamp(3.0, 60.0);
        }
      }
    }

    final List<List<OffsetLike>> rings = _decodeGeometryRings(
      geomCmds,
      invExtent: invExtent,
      closeRing: geomType == MvtGeomType.polygon,
    );
    if (rings.isEmpty) return;

    if (layerName == 'water' && geomType == MvtGeomType.polygon) {
      water.add(rings);
    } else if ((layerName == 'park' ||
            layerName == 'landuse' ||
            layerName == 'landcover') &&
        geomType == MvtGeomType.polygon) {
      if (classTag.isEmpty ||
          classTag == 'park' ||
          classTag == 'grass' ||
          classTag == 'wood' ||
          classTag == 'forest' ||
          classTag == 'recreation_ground' ||
          classTag == 'cemetery' ||
          classTag == 'pitch') {
        parks.add(rings);
      }
    } else if (layerName == 'building' && geomType == MvtGeomType.polygon) {
      buildings.add(
        MvtFeature(
          type: MvtGeomType.polygon,
          rings: rings,
          classTag: classTag,
          renderHeight: renderHeight,
        ),
      );
    } else if (layerName == 'transportation' &&
        geomType == MvtGeomType.lineString) {
      if (classTag == 'motorway' ||
          classTag == 'trunk' ||
          classTag == 'primary') {
        highwayRoads.addAll(rings);
      } else if (classTag == 'secondary' || classTag == 'tertiary') {
        majorRoads.addAll(rings);
      } else if (classTag != 'ferry' && classTag != 'path') {
        minorRoads.addAll(rings);
      }
    }
  }

  static List<List<OffsetLike>> _decodeGeometryRings(
    List<int> cmds, {
    required double invExtent,
    required bool closeRing,
  }) {
    final List<List<OffsetLike>> out = <List<OffsetLike>>[];
    List<OffsetLike>? current;
    int cursorX = 0;
    int cursorY = 0;
    int i = 0;

    while (i < cmds.length) {
      final int cmdHeader = cmds[i++];
      final int cmdId = cmdHeader & 0x07;
      final int cmdCount = cmdHeader >> 3;

      if (cmdId == 1) {
        // MoveTo
        for (int c = 0; c < cmdCount && i + 1 < cmds.length; c++) {
          if (current != null && current.length >= 2) {
            out.add(current);
          }
          final int dx = _zigZagDecode(cmds[i++]);
          final int dy = _zigZagDecode(cmds[i++]);
          cursorX += dx;
          cursorY += dy;
          current = <OffsetLike>[
            OffsetLike(cursorX * invExtent, cursorY * invExtent),
          ];
        }
      } else if (cmdId == 2) {
        // LineTo
        current ??= <OffsetLike>[];
        for (int c = 0; c < cmdCount && i + 1 < cmds.length; c++) {
          final int dx = _zigZagDecode(cmds[i++]);
          final int dy = _zigZagDecode(cmds[i++]);
          cursorX += dx;
          cursorY += dy;
          current.add(OffsetLike(cursorX * invExtent, cursorY * invExtent));
        }
      } else if (cmdId == 7) {
        // ClosePath
        if (closeRing && current != null && current.length >= 3) {
          current.add(current.first);
          out.add(current);
          current = null;
        }
      } else {
        break;
      }
    }

    if (current != null && current.length >= 2) {
      out.add(current);
    }
    return out;
  }

  static int _zigZagDecode(int n) => (n >> 1) ^ -(n & 1);
}

class _ProtoSlice {
  const _ProtoSlice(this.start, this.end);
  final int start;
  final int end;
}

class _ProtoReader {
  _ProtoReader(this.bytes, this.pos, this.limit);

  final Uint8List bytes;
  int pos;
  final int limit;

  bool get isAtEnd => pos >= limit;

  int readVarint() {
    int result = 0;
    int shift = 0;
    while (pos < limit) {
      final int b = bytes[pos++];
      result |= (b & 0x7F) << shift;
      if ((b & 0x80) == 0) return result;
      shift += 7;
      if (shift > 63) break;
    }
    return result;
  }

  List<int> readPackedVarints() {
    final int len = readVarint();
    final int end = math.min(limit, pos + len);
    final List<int> list = <int>[];
    while (pos < end) {
      list.add(readVarint());
    }
    pos = end;
    return list;
  }

  String readString() {
    final int len = readVarint();
    final int end = math.min(limit, pos + len);
    final String s = String.fromCharCodes(bytes, pos, end);
    pos = end;
    return s;
  }

  double readFloat32() {
    if (pos + 4 > limit) {
      pos = limit;
      return 0.0;
    }
    final ByteData bd = ByteData.sublistView(bytes, pos, pos + 4);
    pos += 4;
    return bd.getFloat32(0, Endian.little);
  }

  double readFloat64() {
    if (pos + 8 > limit) {
      pos = limit;
      return 0.0;
    }
    final ByteData bd = ByteData.sublistView(bytes, pos, pos + 8);
    pos += 8;
    return bd.getFloat64(0, Endian.little);
  }

  void skipField(int wireType) {
    switch (wireType) {
      case 0:
        readVarint();
        break;
      case 1:
        pos = math.min(limit, pos + 8);
        break;
      case 2:
        final int len = readVarint();
        pos = math.min(limit, pos + len);
        break;
      case 5:
        pos = math.min(limit, pos + 4);
        break;
      default:
        pos = limit;
        break;
    }
  }
}
