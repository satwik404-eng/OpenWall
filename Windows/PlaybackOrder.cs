namespace OpenWall.Windows;
public sealed class PlaybackOrder {
    private readonly List<string> bag = [], history = [], future = [];
    public void Record(string? current, string selected) {
        if (current is not null && current != selected) history.Add(current);
        if (history.Count > 200) history.RemoveRange(0, history.Count - 200);
        future.Clear(); bag.RemoveAll(id => id == selected);
    }
    public string? Next(string? current, IReadOnlyList<string> candidates, bool shuffled) {
        if (candidates.Count == 0) return null;
        future.RemoveAll(id => !candidates.Contains(id));
        string result;
        if (future.Count > 0) { result = future[^1]; future.RemoveAt(future.Count - 1); }
        else if (shuffled) {
            bag.RemoveAll(id => id == current || !candidates.Contains(id));
            if (bag.Count == 0) bag.AddRange(candidates.Where(id => id != current).OrderBy(_ => Random.Shared.Next()));
            result = bag.Count == 0 ? candidates[0] : bag[0];
            if (bag.Count > 0) bag.RemoveAt(0);
        } else {
            var index = Array.IndexOf(candidates.ToArray(), current);
            result = candidates[(index + 1) % candidates.Count];
        }
        if (current is not null && result != current) history.Add(current);
        if (history.Count > 200) history.RemoveRange(0, history.Count - 200);
        return result;
    }
    public string? Previous(string? current, IReadOnlyList<string> candidates) {
        if (candidates.Count == 0) return null;
        history.RemoveAll(id => !candidates.Contains(id));
        var index = Math.Max(0, Array.IndexOf(candidates.ToArray(), current));
        var result = history.Count > 0 ? history[^1] : candidates[(index - 1 + candidates.Count) % candidates.Count];
        if (history.Count > 0) history.RemoveAt(history.Count - 1);
        if (current is not null && current != result) future.Add(current);
        return result;
    }
}
