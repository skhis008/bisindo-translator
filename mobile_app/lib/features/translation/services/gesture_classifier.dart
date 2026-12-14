import 'dart:math' as math;

import 'package:hand_landmarker/hand_landmarker.dart';

/// Rule-based classifier for a small set of static BISINDO-friendly gestures.
/// This is a lightweight on-device fallback (no paid model). For production,
/// replace/extend with a trained TFLite classifier on top of landmarks.
class GestureClassifier {
  /// Returns (gloss, confidence) or null when no gesture is confident.
  static ({String gloss, double confidence})? classify(Hand hand) {
    final lm = hand.landmarks;
    if (lm.length < 21) return null;

    final fingers = _fingerStates(lm);
    final extendedCount = fingers.where((e) => e).length;

    final thumb = fingers[0];
    final index = fingers[1];
    final middle = fingers[2];
    final ring = fingers[3];
    final pinky = fingers[4];

    // HALO: open palm (all fingers extended)
    if (extendedCount >= 4 && index && middle && ring && pinky) {
      return (gloss: 'HALO', confidence: 0.90);
    }

    // TIDAK: fist (no fingers extended)
    if (extendedCount == 0) {
      return (gloss: 'TIDAK', confidence: 0.88);
    }

    // SAYA: index pointing (only index extended)
    if (index && !middle && !ring && !pinky) {
      final tip = lm[8];
      final pip = lm[6];
      if ((pip.y - tip.y) > 0.05) {
        return (gloss: 'SAYA', confidence: 0.86);
      }
    }

    // IYA/BAIK: thumbs up
    if (thumb && !index && !middle && !ring && !pinky) {
      final thumbTip = lm[4];
      final thumbIp = lm[3];
      if ((thumbIp.y - thumbTip.y) > 0.03) {
        return (gloss: 'IYA', confidence: 0.84);
      }
    }

    // MINTA_TOLONG: shaka (thumb + pinky)
    if (thumb && pinky && !index && !middle && !ring) {
      return (gloss: 'MINTA_TOLONG', confidence: 0.80);
    }

    // APA: L shape (thumb + index spread)
    if (thumb && index && !middle && !ring && !pinky) {
      if (_distance(lm[4], lm[8]) > 0.15) {
        return (gloss: 'APA', confidence: 0.76);
      }
      return (gloss: 'MAU', confidence: 0.72);
    }

    // NAMA: V sign
    if (index && middle && !ring && !pinky) {
      return (gloss: 'NAMA', confidence: 0.78);
    }

    // DAFTAR: three fingers
    if (index && middle && ring && !pinky) {
      return (gloss: 'DAFTAR', confidence: 0.72);
    }

    // KULIAH: four fingers, thumb tucked
    if (!thumb && index && middle && ring && pinky) {
      return (gloss: 'KULIAH', confidence: 0.80);
    }

    // TERIMA_KASIH: loose default for mostly-open hand
    if (extendedCount >= 3) {
      return (gloss: 'TERIMA_KASIH', confidence: 0.68);
    }

    return null;
  }

  /// Returns [thumb, index, middle, ring, pinky] extended states.
  static List<bool> _fingerStates(List<Landmark> lm) {
    final wrist = lm[0];
    final indexMcp = lm[5];
    final thumbTip = lm[4];
    final thumbIp = lm[3];
    final thumbExtended = _distance(thumbTip, indexMcp) > _distance(thumbIp, indexMcp) * 0.9
        && _distance(thumbTip, wrist) > _distance(thumbIp, wrist);

    bool fingerExtended(int tip, int pip) {
      final dTip = _distance(lm[tip], wrist);
      final dPip = _distance(lm[pip], wrist);
      final vertical = (lm[pip].y - lm[tip].y) > 0.02;
      return dTip > dPip && vertical;
    }

    final index = fingerExtended(8, 6);
    final middle = fingerExtended(12, 10);
    final ring = fingerExtended(16, 14);
    final pinky = fingerExtended(20, 18);

    final thumbSpread = (thumbTip.x - lm[2].x).abs() > 0.06;
    return [thumbExtended || thumbSpread, index, middle, ring, pinky];
  }

  static double _distance(Landmark a, Landmark b) {
    final dx = a.x - b.x;
    final dy = a.y - b.y;
    final dz = a.z - b.z;
    return math.sqrt(dx * dx + dy * dy + dz * dz);
  }
}
