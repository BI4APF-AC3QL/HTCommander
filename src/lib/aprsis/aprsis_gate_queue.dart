//
// Bounded short-lived queue for RF packets awaiting APRS-IS recovery.
//

class PendingAprsIsGateLine {
  const PendingAprsIsGateLine(this.line, this.queuedAt);

  final String line;
  final DateTime queuedAt;
}

/// Keeps only recent RF-heard lines while APRS-IS reconnects. Old packets are
/// deliberately discarded so a long outage cannot replay stale positions.
class AprsIsGateQueue {
  AprsIsGateQueue({
    this.maxEntries = 100,
    this.maxAge = const Duration(seconds: 30),
  }) : assert(maxEntries > 0),
       assert(maxAge > Duration.zero);

  final int maxEntries;
  final Duration maxAge;
  final List<PendingAprsIsGateLine> _entries = [];

  int get length => _entries.length;
  bool get isEmpty => _entries.isEmpty;

  PendingAprsIsGateLine? takeNext(DateTime now) {
    prune(now);
    return _entries.isEmpty ? null : _entries.removeAt(0);
  }

  /// Restores a failed send at the front to preserve receive order. If new
  /// frames filled the queue while the write was pending, the newest is evicted.
  bool putBackFirst(PendingAprsIsGateLine entry, DateTime now) {
    prune(now);
    var evictedNewest = false;
    if (_entries.length >= maxEntries) {
      _entries.removeLast();
      evictedNewest = true;
    }
    _entries.insert(0, entry);
    return evictedNewest;
  }

  /// Removes expired entries and returns the number removed.
  int prune(DateTime now) {
    final before = _entries.length;
    _entries.removeWhere((entry) => now.difference(entry.queuedAt) > maxAge);
    return before - _entries.length;
  }

  /// Adds [line], dropping the oldest item when the bounded queue is full.
  /// Returns true when an older item had to be evicted.
  bool add(String line, DateTime now) {
    prune(now);
    var evicted = false;
    if (_entries.length >= maxEntries) {
      _entries.removeAt(0);
      evicted = true;
    }
    _entries.add(PendingAprsIsGateLine(line, now));
    return evicted;
  }

  /// Returns all unexpired entries in receive order and empties the queue.
  List<PendingAprsIsGateLine> takeAll(DateTime now) {
    prune(now);
    final result = List<PendingAprsIsGateLine>.unmodifiable(_entries);
    _entries.clear();
    return result;
  }

  void clear() => _entries.clear();
}
