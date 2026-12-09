/**
 * Reusable schema helpers for metadata-driven screens.
 *
 * - Resolve field paths ('Name', 'Account.Owner.Name') against the schema and the
 *   running user's field access, returning schema casing or null. Safe to use for
 *   building dynamic SOQL from client-supplied field lists.
 * - List which of a set of fields the user can update.
 * - Build AuraHandledExceptions whose message reaches the LWC (including DML messages).
 *
 * Describe results are cached per transaction.
 */
public with sharing class PgpSchemaUtil {

    public static final Integer MAX_PATH_DEPTH = 3;

    private static Map<SObjectType, Map<String, SObjectField>> fieldCache =
        new Map<SObjectType, Map<String, SObjectField>>();
    private static Map<SObjectType, Map<String, DescribeFieldResult>> relationshipCache =
        new Map<SObjectType, Map<String, DescribeFieldResult>>();

    /**
     * Resolves each path; readable ones are returned (schema casing, de-duplicated),
     * the rest are appended to `missing` exactly as requested.
     */
    public static Set<String> resolvePaths(SObjectType root, List<String> paths, List<String> missing) {
        Set<String> result = new Set<String>();
        if (paths == null) {
            return result;
        }
        for (String path : paths) {
            String canonical = String.isBlank(path) ? null : canonicalPath(root, path.trim());
            if (canonical == null) {
                if (missing != null) {
                    missing.add(path);
                }
            } else {
                result.add(canonical);
            }
        }
        return result;
    }

    /** Path in schema casing, or null if any hop is missing, polymorphic or unreadable. */
    public static String canonicalPath(SObjectType root, String path) {
        List<String> parts = path.split('\\.');
        if (parts.size() > MAX_PATH_DEPTH) {
            return null;
        }
        SObjectType current = root;
        List<String> out = new List<String>();
        for (Integer i = 0; i < parts.size() - 1; i++) {
            DescribeFieldResult lookup = relationship(current, parts[i]);
            if (lookup == null) {
                return null;
            }
            out.add(lookup.getRelationshipName());
            current = lookup.getReferenceTo()[0];
        }
        SObjectField field = fieldMap(current).get(parts[parts.size() - 1]);
        if (field == null || !field.getDescribe().isAccessible()) {
            return null;
        }
        out.add(field.getDescribe().getName());
        return String.join(out, '.');
    }

    /** Direct fields (no relationship paths) from `paths` that the user can update. */
    public static List<String> updateableFields(SObjectType t, Set<String> paths) {
        List<String> result = new List<String>();
        Map<String, SObjectField> fields = fieldMap(t);
        for (String path : paths) {
            SObjectField f = path.contains('.') ? null : fields.get(path);
            if (f != null && f.getDescribe().isUpdateable()) {
                result.add(f.getDescribe().getName());
            }
        }
        return result;
    }

    public static Map<String, SObjectField> fieldMap(SObjectType t) {
        if (!fieldCache.containsKey(t)) {
            fieldCache.put(t, t.getDescribe().fields.getMap());
        }
        return fieldCache.get(t);
    }

    /** AuraHandledException whose message is visible to the client. */
    public static AuraHandledException auraError(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }

    /** Same, using the first DML message (validation rule / flow error) when available. */
    public static AuraHandledException auraError(Exception e) {
        if (e instanceof DmlException) {
            return auraError(((DmlException) e).getDmlMessage(0));
        }
        return auraError(e.getMessage());
    }

    private static DescribeFieldResult relationship(SObjectType t, String name) {
        if (!relationshipCache.containsKey(t)) {
            Map<String, DescribeFieldResult> rels = new Map<String, DescribeFieldResult>();
            for (SObjectField f : fieldMap(t).values()) {
                DescribeFieldResult d = f.getDescribe();
                if (d.getRelationshipName() != null && d.getReferenceTo().size() == 1 && d.isAccessible()) {
                    rels.put(d.getRelationshipName().toLowerCase(), d);
                }
            }
            relationshipCache.put(t, rels);
        }
        return relationshipCache.get(t).get(name.toLowerCase());
    }
}