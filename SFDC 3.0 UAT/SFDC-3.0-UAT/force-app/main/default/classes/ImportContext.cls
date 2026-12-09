/**
 * ImportContext
 * -------------
 * Per-invocation working state shared between the generic ImportEngine and the
 * object-specific ImportObjectConfig. Everything that needs a query is computed
 * once, up front, into this object (see ImportObjectConfig.prepareContext) so
 * the per-row loop never touches the database.
 */
public class ImportContext {
    public ImportObjectConfig config;
    public Schema.DescribeSObjectResult describe;
    public List<ImportRow> rows;
    // Field-set members that are createable and of a type the importer can
    // convert a raw string into, keyed by lower-case API name, in field-set order.
    public Map<String, Schema.DescribeFieldResult> convertibleFieldsByLower = new Map<String, Schema.DescribeFieldResult>();

    // Per-row, per-field specific error messages produced during normalizeRow
    // (e.g. "Associated Account 'Foo' was not found."). Keyed by row number then
    // lower-case field API name. Used in place of the generic "X is required."
    private Map<Integer, Map<String, String>> rowFieldErrors = new Map<Integer, Map<String, String>>();

    // Free-form store for config-specific bulk data (picklist value sets,
    // name->Id maps, running-user country, ...).
    public Map<String, Object> bag = new Map<String, Object>();

    public void addFieldError(Integer rowNumber, String fieldApiName, String message) {
        if (!rowFieldErrors.containsKey(rowNumber)) {
            rowFieldErrors.put(rowNumber, new Map<String, String>());
        }
        rowFieldErrors.get(rowNumber).put(fieldApiName.toLowerCase(), message);
    }

    public String fieldError(Integer rowNumber, String fieldApiName) {
        Map<String, String> byField = rowFieldErrors.get(rowNumber);
        return byField == null ? null : byField.get(fieldApiName.toLowerCase());
    }
}