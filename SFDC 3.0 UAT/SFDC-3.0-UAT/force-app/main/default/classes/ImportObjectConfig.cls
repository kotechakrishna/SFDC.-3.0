/**
 * ImportObjectConfig
 * ------------------
 * Base class + registry for the generic import framework. One subclass per
 * supported object holds everything object-specific: which field set drives the
 * template/mapping, which fields are mandatory, the duplicate rule, fuzzy
 * matching, special validations, defaulting and reference resolution.
 *
 * The generic mechanics (file parsing on the client, field-set-driven template,
 * preview/commit orchestration, bulk insert, results) live in ImportEngine /
 * GenericImportController and never need to change to add a new object — just
 * add a subclass and one REGISTRY entry.
 */
public with sharing abstract class ImportObjectConfig {

    // configKey (from the LWC) -> config class. Add a line here to support a new object.
    private static final Map<String, Type> REGISTRY = new Map<String, Type>{
        'Lead' => LeadImportConfig.class,
        'Competitor__c' => CompetitorImportConfig.class
    };

    public static ImportObjectConfig forKey(String configKey) {
        Type configType = String.isBlank(configKey) ? null : REGISTRY.get(configKey);
        if (configType == null) {
            throw new AuraHandledException('Unknown import configuration: ' + configKey);
        }
        return (ImportObjectConfig) configType.newInstance();
    }

    public static Set<String> registeredKeys() {
        return REGISTRY.keySet();
    }

    // ---------------- identity (subclass supplies) ----------------

    public abstract String objectApiName();
    public abstract String fieldSetName();
    public abstract List<String> mandatoryFields();

    // ---------------- duplicate detection ----------------

    public virtual List<String> duplicateMatchFields() {
        return new List<String>();
    }
    // false => a row is a duplicate when ANY match field equals an existing value.
    // true  => a row is a duplicate only when ALL match fields jointly match one existing record.
    public virtual Boolean duplicateMatchComposite() {
        return false;
    }

    // ---------------- hooks ----------------

    // Alternate columns that also satisfy a mandatory field, for the client-side
    // "missing column" warning only, e.g. { 'LastName' => ['Name'] }.
    public virtual Map<String, List<String>> mandatoryAliases() {
        return new Map<String, List<String>>();
    }

    // Friendly header spellings -> field API name, used only as a matching aid
    // for the client and only when the target is a real field-set member.
    public virtual Map<String, String> headerAliases() {
        return new Map<String, String>();
    }

    // Allowed values per field for the template dropdowns / edit UI. Keys = field
    // API names; values = the exact text a user should enter. Never used for validation.
    public virtual Map<String, List<String>> importOptions() {
        return new Map<String, List<String>>();
    }

    // Field-set members to keep out of the sample template / accepted columns
    // even though they are createable (e.g. Lead.Status, set by the import).
    public virtual Set<String> templateExcludedFields() {
        return new Set<String>();
    }

    // Field API names the config places onto the record itself in applyDefaults
    // (special handling) — the generic field-set apply pass skips these.
    public virtual Set<String> selfManagedFields() {
        return new Set<String>();
    }

    // One place for every query the import needs; runs once per invocation.
    public virtual void prepareContext(ImportContext ctx) {}

    // Fuzzy matching, defaulting, reference (name -> Id) resolution. Mutates the
    // row in place (row.put(...)); records field-specific failures via
    // ctx.addFieldError(...). No SOQL/DML here — use ctx.bag data from prepareContext.
    public virtual void normalizeRow(ImportRow row, ImportContext ctx) {}

    // Object-specific validation beyond mandatory-field presence and per-field
    // type-convertibility (both handled generically). Return plain messages.
    public virtual List<String> extraValidations(ImportRow row, ImportContext ctx) {
        return new List<String>();
    }

    // Place values the generic apply pass skipped (selfManagedFields) and any
    // constant defaults onto the record.
    public virtual void applyDefaults(SObject record, ImportRow row, ImportContext ctx) {}

    public virtual Database.DMLOptions dmlOptions() {
        Database.DMLOptions options = new Database.DMLOptions();
        options.optAllOrNone = false;
        // A "Create Anyway" row already matched an existing record's key, so the
        // org's own duplicate rule would otherwise block it. This only ever
        // takes effect for a row the user explicitly approved.
        options.duplicateRuleHeader.allowSave = true;
        return options;
    }

    // The value used for a mandatory-field presence check — override for "or"
    // fallbacks (Lead: LastName satisfied by Name, Country by CountryCode).
    public virtual String mandatoryValue(ImportRow row, String apiName, ImportContext ctx) {
        return row.get(apiName);
    }

    // The value used to build a duplicate-match key for one field on an uploaded
    // row — override where the key isn't a literal column (Lead: 'Name' is the
    // First+Last name, there is no Name column in the file).
    public virtual String duplicateKeyValue(ImportRow row, String apiName, ImportContext ctx) {
        return row.get(apiName);
    }

    // Best-effort display name for the results table.
    public virtual String displayName(ImportRow row) {
        for (String field : mandatoryFields()) {
            String value = row.get(field);
            if (String.isNotBlank(value)) {
                return value;
            }
        }
        return row.rowNumber != null ? 'Row ' + row.rowNumber : null;
    }

    // ---------------- shared describe helpers ----------------

    public Schema.DescribeSObjectResult describeObject() {
        SObject prototype = (SObject) Type.forName(objectApiName()).newInstance();
        return prototype.getSObjectType().getDescribe();
    }

    public virtual String objectLabel() {
        return describeObject().getLabel();
    }

    public virtual void ensureCreateAccess() {
        if (!describeObject().isCreateable()) {
            throw new AuraHandledException(
                'You do not have permission to create ' + objectLabel() + ' records. Please contact your administrator.'
            );
        }
    }

    // Active picklist values for a field, straight from schema.
    protected Set<String> activePicklistValues(Schema.SObjectField field) {
        Set<String> values = new Set<String>();
        for (Schema.PicklistEntry entry : field.getDescribe().getPicklistValues()) {
            if (entry.isActive()) {
                values.add(entry.getValue());
            }
        }
        return values;
    }

    protected String coalesce(String preferred, String fallback) {
        return String.isNotBlank(preferred) ? preferred : fallback;
    }
}