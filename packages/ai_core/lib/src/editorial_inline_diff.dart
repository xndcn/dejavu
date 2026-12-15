import 'dart:typed_data';

enum EditorialDiffKind { equal, delete, insert }

final class EditorialDiffSegment {
  const EditorialDiffSegment(this.kind, this.text);
  final EditorialDiffKind kind;
  final String text;
}

final _word = RegExp(r'[A-Za-z0-9_]+|.', unicode: true, dotAll: true);
final _sentence = RegExp(r'[^。！？\n]*[。！？\n]|[^。！？\n]+');

/// Keep two lossless projections: omit insertions for the original, deletions
/// for the revision. A contiguous edit always shows the deletion first.
List<EditorialDiffSegment> computeEditorialInlineDiff(
  String original,
  String revised,
) {
  final result = <EditorialDiffSegment>[];
  void emit(EditorialDiffKind kind, String text) {
    if (text.isEmpty) return;
    result.add(EditorialDiffSegment(kind, text));
  }

  void compare(String before, String after, RegExp pattern) {
    List<String> split(String text) =>
        pattern.allMatches(text).map((m) => m[0]!).toList();
    final a = split(before), b = split(after);
    var start = 0, endA = a.length, endB = b.length;
    while (start < endA && start < endB && a[start] == b[start]) {
      start++;
    }
    while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
      endA--;
      endB--;
    }
    final width = endB - start + 1;
    final cells = (endA - start + 1) * width;
    // Bound both memory and synchronous layout work for long drafts.
    if (cells > 1000000 && pattern == _word) {
      compare(before, after, _sentence);
      return;
    }
    var i = start, j = start;
    var same = 0;
    if (i < endA && j < endB && cells <= 1000000) {
      final lengths = Uint32List(cells);
      int at(int x, int y) => (x - start) * width + y - start;
      for (var x = endA - 1; x >= start; x--) {
        for (var y = endB - 1; y >= start; y--) {
          final down = lengths[at(x + 1, y)], right = lengths[at(x, y + 1)];
          lengths[at(x, y)] = a[x] == b[y]
              ? lengths[at(x + 1, y + 1)] + 1
              : down >= right
              ? down
              : right;
        }
      }
      while (i < endA && j < endB) {
        if (a[i] == b[j]) {
          i++;
          j++;
          continue;
        }
        emit(EditorialDiffKind.equal, a.getRange(same, i).join());
        final oldStart = i, newStart = j;
        while (i < endA && j < endB && a[i] != b[j]) {
          if (lengths[at(i + 1, j)] >= lengths[at(i, j + 1)]) {
            i++;
          } else {
            j++;
          }
        }
        if (i == endA || j == endB) {
          i = endA;
          j = endB;
        }
        emit(EditorialDiffKind.delete, a.getRange(oldStart, i).join());
        emit(EditorialDiffKind.insert, b.getRange(newStart, j).join());
        same = i;
      }
    }
    if (i == endA && j == endB) {
      emit(EditorialDiffKind.equal, a.skip(same).join());
    } else {
      emit(EditorialDiffKind.equal, a.getRange(same, i).join());
      emit(EditorialDiffKind.delete, a.getRange(i, endA).join());
      emit(EditorialDiffKind.insert, b.getRange(j, endB).join());
      emit(EditorialDiffKind.equal, a.skip(endA).join());
    }
  }

  compare(original, revised, _word);
  return result;
}
