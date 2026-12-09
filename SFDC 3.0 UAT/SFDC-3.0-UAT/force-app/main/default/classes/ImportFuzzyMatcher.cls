/**
 * ImportFuzzyMatcher
 * -----------------
 * Shared, object-agnostic fuzzy string matching for the generic import
 * framework. Used for two things today:
 *   - Line of Business picklist synonym / typo resolution (LeadImportConfig)
 *   - Account / Lead name -> Id resolution for Competitor lookups (CompetitorImportConfig)
 *
 * All matching is in-memory over a caller-supplied candidate map — this class
 * never issues SOQL — so it is safe to call inside a per-row loop.
 */
public with sharing class ImportFuzzyMatcher {

    // Lowercase + strip everything but letters/digits, so spacing, casing and
    // punctuation differences never block a match ("Sri Lanka" == "srilanka").
    public static String normalizeKey(String value) {
        return String.isBlank(value) ? '' : value.toLowerCase().replaceAll('[^a-z0-9]', '');
    }

    /**
     * Resolves a raw input string to one canonical value from
     * `normalizedCandidateToCanonical` (keyed by normalizeKey()).
     *
     * Order of resolution:
     *   1. exact normalized-key hit
     *   2. closest Levenshtein match, but ONLY when it is both unambiguous
     *      (a single canonical value at the smallest distance) and close
     *      (<= roughly one edit per three input characters).
     * Returns null when nothing is confident enough — the caller then reports
     * the value as invalid / not found rather than guessing.
     */
    public static String bestUnambiguousMatch(String rawInput, Map<String, String> normalizedCandidateToCanonical) {
        if (String.isBlank(rawInput) || normalizedCandidateToCanonical == null || normalizedCandidateToCanonical.isEmpty()) {
            return null;
        }
        String key = normalizeKey(rawInput);
        if (normalizedCandidateToCanonical.containsKey(key)) {
            return normalizedCandidateToCanonical.get(key);
        }
        if (key.length() < 4) {
            return null;
        }
        Integer threshold = key.length() <= 4 ? 1 : (key.length() <= 9 ? 2 : 3);
        Integer bestDistance = -1;
        String bestCanonical = null;
        Boolean ambiguous = false;
        for (String candidateKey : normalizedCandidateToCanonical.keySet()) {
            if (String.isBlank(candidateKey)) {
                continue;
            }
            Integer distance = key.getLevenshteinDistance(candidateKey, threshold);
            if (distance < 0) {
                continue;
            }
            String canonical = normalizedCandidateToCanonical.get(candidateKey);
            if (bestCanonical == null || distance < bestDistance) {
                bestDistance = distance;
                bestCanonical = canonical;
                ambiguous = false;
            } else if (distance == bestDistance && canonical != bestCanonical) {
                ambiguous = true;
            }
        }
        if (bestCanonical == null || ambiguous) {
            return null;
        }
        return (bestDistance * 3 <= key.length()) ? bestCanonical : null;
    }
}