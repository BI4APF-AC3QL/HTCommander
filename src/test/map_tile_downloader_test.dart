import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:htcommander/utils/map_tile_downloader.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test(
    'rejects oversized offline map downloads before creating a client',
    () async {
      var progress = (0, 0);
      final cancel = ValueNotifier<bool>(false);
      addTearDown(cancel.dispose);

      final downloaded = await downloadTilesInBounds(
        sw: const LatLng(-80, -170),
        ne: const LatLng(80, 170),
        minZoom: 0,
        maxZoom: 18,
        onProgress: (done, total) => progress = (done, total),
        cancel: cancel,
      );

      expect(downloaded, 0);
      expect(progress.$1, 0);
      expect(progress.$2, greaterThan(kMaxMapCacheTiles));
    },
  );
}
