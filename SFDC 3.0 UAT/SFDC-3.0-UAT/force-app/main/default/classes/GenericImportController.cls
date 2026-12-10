/**
 * GenericImportController
 * -----------------------
 * Single @AuraEnabled surface for the reusable "Import <Object>" LWC
 * (c-generic-import). Behaviour is driven entirely by an ImportObjectConfig
 * chosen by `configKey` (see ImportObjectConfig.REGISTRY) — Lead and Competitor
 * today, more objects by adding a subclass.
 *
 * Bulk-safe: every query runs once, up front (config.prepareContext + one
 * duplicate-index load); the per-row loop touches neither SOQL nor DML; a
 * single Database.insert commits the batch.
 *
 * Security: runs "with sharing", checks object createability before DML, and
 * treats the client payload as untrusted (only field-set members are ever
 * written).
 */
public with sharing class GenericImportController {

    // Field types the importer can safely convert a raw CSV/Excel string into.
    private static final Set<Schema.DisplayType> SUPPORTED_TYPES = new Set<Schema.DisplayType>{
        Schema.DisplayType.STRING, Schema.DisplayType.TEXTAREA, Schema.DisplayType.PICKLIST,
        Schema.DisplayType.MULTIPICKLIST, Schema.DisplayType.PHONE, Schema.DisplayType.EMAIL,
        Schema.DisplayType.URL, Schema.DisplayType.BOOLEAN, Schema.DisplayType.DOUBLE,
        Schema.DisplayType.CURRENCY, Schema.DisplayType.PERCENT, Schema.DisplayType.INTEGER,
        Schema.DisplayType.DATE, Schema.DisplayType.DATETIME, Schema.DisplayType.REFERENCE
    };

    // ==================== DTOs ====================

    public class ImportFieldInfo {
        @AuraEnabled public String apiName;
        @AuraEnabled public String label;
        @AuraEnabled public String dataType;
        @AuraEnabled public Boolean isReference;
        @AuraEnabled public List<String> options;
    }

    public class ImportMetadata {
        @AuraEnabled public String objectApiName;
        @AuraEnabled public String objectLabel;
        @AuraEnabled public List<ImportFieldInfo> fields;
        @AuraEnabled public List<String> mandatoryApiNames;
        @AuraEnabled public Map<String, List<String>> mandatoryAliases;
        @AuraEnabled public List<String> duplicateMatchApiNames;
        @AuraEnabled public Map<String, String> headerAliases;
    }

    public class ImportResult implements Comparable {
        @AuraEnabled public Integer rowNumber;
        @AuraEnabled public String status;
        @AuraEnabled public String recordName;
        @AuraEnabled public String errorMessage;
        @AuraEnabled public String recordId;

        public ImportResult(Integer rowNumber, String status, String recordName, String errorMessage, String recordId) {
            this.rowNumber = rowNumber;
            this.status = status;
            this.recordName = recordName;
            this.errorMessage = errorMessage;
            this.recordId = recordId;
        }
        public Integer compareTo(Object other) {
            Integer o = ((ImportResult) other).rowNumber;
            if (rowNumber == o) return 0;
            return rowNumber > o ? 1 : -1;
        }
    }

    public class ImportSummary {
        @AuraEnabled public Integer totalRecords;
        @AuraEnabled public Integer successCount;
        @AuraEnabled public Integer failureCount;
        @AuraEnabled public List<ImportResult> results;
    }

    public class DuplicateFieldColumn {
        @AuraEnabled public String apiName;
        @AuraEnabled public String label;
    }
    public class DuplicateRecordInfo {
        @AuraEnabled public String recordId;
        @AuraEnabled public Map<String, String> fieldValues;
    }
    public class DuplicateMatchResult {
        @AuraEnabled public List<DuplicateFieldColumn> columns;
        @AuraEnabled public List<DuplicateRecordInfo> records;
    }

    // ==================== @AuraEnabled surface ====================

    @AuraEnabled(cacheable=true)
    public static ImportMetadata getImportMetadata(String configKey) {
        ImportObjectConfig config = ImportObjectConfig.forKey(configKey);
        ImportMetadata meta = new ImportMetadata();
        meta.objectApiName = config.objectApiName();
        meta.objectLabel = config.objectLabel();
        meta.fields = new List<ImportFieldInfo>();
        Set<String> excluded = lowerSet(config.templateExcludedFields());
        Map<String, List<String>> configOptions = config.importOptions();
        Map<String, List<String>> optionsByField = new Map<String, List<String>>();
        for (String optKey : configOptions.keySet()) {
            optionsByField.put(optKey.toLowerCase(), configOptions.get(optKey));
        }
        for (Schema.DescribeFieldResult dfr : orderedFieldSetDescribes(config)) {
            if (excluded.contains(dfr.getName().toLowerCase())) {
                continue;
            }
            if (!dfr.isCreateable() || !SUPPORTED_TYPES.contains(dfr.getType())) {
                continue;
            }
            ImportFieldInfo info = new ImportFieldInfo();
            info.apiName = dfr.getName();
            info.label = dfr.getLabel();
            info.dataType = dfr.getType().name();
            info.isReference = dfr.getType() == Schema.DisplayType.REFERENCE;
            info.options = optionsByField.get(dfr.getName().toLowerCase());
            meta.fields.add(info);
        }
        meta.mandatoryApiNames = config.mandatoryFields();
        meta.mandatoryAliases = config.mandatoryAliases();
        meta.duplicateMatchApiNames = config.duplicateMatchFields();
        meta.headerAliases = config.headerAliases();
        return meta;
    }

    @AuraEnabled
    public static ImportSummary previewRecords(String configKey, String rowsJson) {
        return runImport(ImportObjectConfig.forKey(configKey), deserializeRows(rowsJson), false);
    }

    @AuraEnabled
    public static ImportSummary importRecords(String configKey, String rowsJson) {
        return runImport(ImportObjectConfig.forKey(configKey), deserializeRows(rowsJson), true);
    }

    // ==================== Engine ====================

    private static ImportSummary runImport(ImportObjectConfig config, List<ImportRow> rows, Boolean commitRecords) {
        ImportSummary summary = new ImportSummary();
        summary.results = new List<ImportResult>();
        summary.successCount = 0;
        summary.failureCount = 0;
        summary.totalRecords = rows == null ? 0 : rows.size();
        if (rows == null || rows.isEmpty()) {
            return summary;
        }

        if (commitRecords) {
            config.ensureCreateAccess();
        }

        ImportContext ctx = new ImportContext();
        ctx.config = config;
        ctx.describe = config.describeObject();
        ctx.rows = rows;
        ctx.convertibleFieldsByLower = buildConvertibleFieldMap(config);

        // Every query the import needs happens here, once.
        config.prepareContext(ctx);

        for (ImportRow row : rows) {
            trimRow(row);
            config.normalizeRow(row, ctx);
        }

        DuplicateIndex dupIndex = new DuplicateIndex(config, ctx);
        dupIndex.loadExisting(rows);
        DuplicateIndex withinFile = new DuplicateIndex(config, ctx);

        List<SObject> toInsert = new List<SObject>();
        List<Integer> rowNumberForInsert = new List<Integer>();
        List<String> nameForInsert = new List<String>();

        for (ImportRow row : rows) {
            Integer rowNum = row.rowNumber;
            String recordName = config.displayName(row);

            List<String> errors = validateRow(row, ctx);
            SObject record = commitRecords ? buildRecord(row, ctx, errors) : null;

            if (!errors.isEmpty()) {
                summary.failureCount++;
                summary.results.add(new ImportResult(rowNum, 'Failed', recordName, String.join(errors, '; '), null));
                continue;
            }

            Boolean isDuplicate = dupIndex.matches(row) || withinFile.matches(row);

            if (!commitRecords) {
                if (isDuplicate) {
                    summary.results.add(new ImportResult(rowNum, 'Duplicate Record', recordName,
                        'An existing ' + config.objectLabel() + ' with a matching ' + String.join(config.duplicateMatchFields(), ' / ') + ' already exists.', null));
                    continue;
                }
                withinFile.register(row);
                summary.results.add(new ImportResult(rowNum, 'Valid', recordName, null, null));
                continue;
            }

            if (isDuplicate && row.duplicateAction != 'CreateAnyway') {
                summary.results.add(new ImportResult(rowNum, 'Discarded', recordName, null, null));
                continue;
            }
            withinFile.register(row);
            toInsert.add(record);
            rowNumberForInsert.add(rowNum);
            nameForInsert.add(recordName);
        }

        if (commitRecords && !toInsert.isEmpty()) {
            List<Database.SaveResult> saveResults = Database.insert(toInsert, config.dmlOptions());
            for (Integer i = 0; i < saveResults.size(); i++) {
                Database.SaveResult sr = saveResults[i];
                if (sr.isSuccess()) {
                    summary.successCount++;
                    summary.results.add(new ImportResult(rowNumberForInsert[i], 'Success', nameForInsert[i], null, sr.getId()));
                } else {
                    summary.failureCount++;
                    List<String> msgs = new List<String>();
                    for (Database.Error e : sr.getErrors()) {
                        msgs.add(e.getMessage());
                    }
                    summary.results.add(new ImportResult(rowNumberForInsert[i], 'Failed', nameForInsert[i], String.join(msgs, '; '), null));
                }
            }
        }

        summary.results.sort();
        return summary;
    }

    // mandatory-field presence + per-field type-convertibility + object-specific rules
    private static List<String> validateRow(ImportRow row, ImportContext ctx) {
        List<String> errors = new List<String>();
        if (row == null) {
            errors.add('Row data is empty.');
            return errors;
        }
        Map<String, Schema.SObjectField> fieldMap = ctx.describe.fields.getMap();
        for (String apiName : ctx.config.mandatoryFields()) {
            if (String.isBlank(ctx.config.mandatoryValue(row, apiName, ctx))) {
                String specific = ctx.fieldError(row.rowNumber, apiName);
                errors.add(specific != null ? specific : fieldLabel(fieldMap, apiName) + ' is required.');
            }
        }
        errors.addAll(ctx.config.extraValidations(row, ctx));
        return errors;
    }

    private static SObject buildRecord(ImportRow row, ImportContext ctx, List<String> errors) {
        SObject record = ctx.describe.getSObjectType().newSObject();
        Set<String> selfManaged = lowerSet(ctx.config.selfManagedFields());
        for (String lowerApiName : ctx.convertibleFieldsByLower.keySet()) {
            if (selfManaged.contains(lowerApiName)) {
                continue;
            }
            Schema.DescribeFieldResult dfr = ctx.convertibleFieldsByLower.get(lowerApiName);
            String raw = row.get(dfr.getName());
            if (String.isBlank(raw)) {
                continue;
            }
            try {
                putConverted(record, dfr, raw.trim());
            } catch (Exception e) {
                errors.add('Invalid value for ' + dfr.getLabel() + ': "' + raw.trim() + '".');
            }
        }
        ctx.config.applyDefaults(record, row, ctx);
        return record;
    }

    // ==================== Duplicate "info" popup ====================

    @AuraEnabled
    public static DuplicateMatchResult getDuplicateMatches(String configKey, String matchKeysJson) {
        ImportObjectConfig config = ImportObjectConfig.forKey(configKey);
        DuplicateMatchResult result = new DuplicateMatchResult();
        result.columns = new List<DuplicateFieldColumn>();
        result.records = new List<DuplicateRecordInfo>();

        Schema.DescribeSObjectResult dsr = config.describeObject();
        if (!dsr.isAccessible()) {
            return result;
        }
        Map<String, String> matchKeys = (Map<String, String>) JSON.deserialize(
            String.isBlank(matchKeysJson) ? '{}' : matchKeysJson, Map<String, String>.class
        );
        Map<String, Schema.SObjectField> fieldMap = dsr.fields.getMap();

        List<String> displayApiNames = new List<String>();
        for (Schema.DescribeFieldResult dfr : orderedFieldSetDescribes(config)) {
            if (dfr.isAccessible()) {
                displayApiNames.add(dfr.getName());
                DuplicateFieldColumn col = new DuplicateFieldColumn();
                col.apiName = dfr.getName();
                col.label = dfr.getLabel();
                result.columns.add(col);
            }
        }
        if (displayApiNames.isEmpty()) {
            return result;
        }

        Map<String, Object> binds = new Map<String, Object>();
        List<String> whereClauses = new List<String>();
        Integer b = 0;
        for (String field : config.duplicateMatchFields()) {
            String value = null;
            for (String k : matchKeys.keySet()) {
                if (k.equalsIgnoreCase(field) && String.isNotBlank(matchKeys.get(k))) {
                    value = matchKeys.get(k).trim();
                }
            }
            Schema.SObjectField sf = fieldMap.get(field);
            if (value == null || sf == null || !sf.getDescribe().isAccessible()) {
                continue;
            }
            String bindName = 'b' + (b++);
            binds.put(bindName, value);
            whereClauses.add(field + ' = :' + bindName);
        }
        if (whereClauses.isEmpty()) {
            return result;
        }

        Set<String> queryFields = new Set<String>(displayApiNames);
        queryFields.add('Id');
        String soql = 'SELECT ' + String.join(new List<String>(queryFields), ', ')
            + ' FROM ' + config.objectApiName()
            + ' WHERE (' + String.join(whereClauses, ' OR ') + ') LIMIT 200';
        for (SObject rec : Database.queryWithBinds(soql, binds, AccessLevel.SYSTEM_MODE)) {
            DuplicateRecordInfo info = new DuplicateRecordInfo();
            info.recordId = String.valueOf(rec.get('Id'));
            info.fieldValues = new Map<String, String>();
            for (String apiName : displayApiNames) {
                Object v = rec.get(apiName);
                info.fieldValues.put(apiName, v == null ? '' : String.valueOf(v));
            }
            result.records.add(info);
        }
        return result;
    }

    // ==================== Duplicate index ====================

    public class DuplicateIndex {
        private ImportObjectConfig config;
        private ImportContext ctx;
        private Boolean composite;
        private List<String> fields;
        private Map<String, Schema.DescribeFieldResult> dfrByLower = new Map<String, Schema.DescribeFieldResult>();
        private Set<String> keys = new Set<String>();

        public DuplicateIndex(ImportObjectConfig config, ImportContext ctx) {
            this.config = config;
            this.ctx = ctx;
            this.composite = config.duplicateMatchComposite();
            this.fields = config.duplicateMatchFields();
            Map<String, Schema.SObjectField> fieldMap = ctx.describe.fields.getMap();
            for (String f : fields) {
                Schema.SObjectField sf = fieldMap.get(f);
                if (sf != null) {
                    dfrByLower.put(f.toLowerCase(), sf.getDescribe());
                }
            }
        }

        public Boolean enabled() {
            return fields != null && !fields.isEmpty();
        }

        private String norm(String field, String value) {
            if (String.isBlank(value)) {
                return null;
            }
            Schema.DescribeFieldResult d = dfrByLower.get(field.toLowerCase());
            if (d != null && d.getType() == Schema.DisplayType.REFERENCE) {
                try {
                    return String.valueOf(Id.valueOf(value.trim()));
                } catch (Exception e) {
                    return value.trim();
                }
            }
            return value.trim().toLowerCase();
        }

        private List<String> keysFor(Map<String, String> valueByField) {
            List<String> out = new List<String>();
            if (composite) {
                List<String> parts = new List<String>();
                for (String f : fields) {
                    String v = norm(f, valueByField.get(f));
                    if (v == null) {
                        return out;
                    }
                    parts.add(f.toLowerCase() + '=' + v);
                }
                out.add(String.join(parts, '&&'));
            } else {
                for (String f : fields) {
                    String v = norm(f, valueByField.get(f));
                    if (v != null) {
                        out.add(f.toLowerCase() + '||' + v);
                    }
                }
            }
            return out;
        }

        private Map<String, String> rowValues(ImportRow row) {
            Map<String, String> values = new Map<String, String>();
            for (String f : fields) {
                values.put(f, config.duplicateKeyValue(row, f, ctx));
            }
            return values;
        }

        public void loadExisting(List<ImportRow> rows) {
            if (!enabled()) {
                return;
            }
            Map<String, Set<String>> valuesByField = new Map<String, Set<String>>();
            for (String f : fields) {
                valuesByField.put(f, new Set<String>());
            }
            for (ImportRow row : rows) {
                Map<String, String> rv = rowValues(row);
                for (String f : fields) {
                    String v = norm(f, rv.get(f));
                    if (v != null) {
                        valuesByField.get(f).add(rv.get(f).trim());
                    }
                }
            }
            Map<String, Object> binds = new Map<String, Object>();
            List<String> whereClauses = new List<String>();
            Integer b = 0;
            for (String f : fields) {
                Schema.DescribeFieldResult d = dfrByLower.get(f.toLowerCase());
                if (d == null || !d.isAccessible() || valuesByField.get(f).isEmpty()) {
                    continue;
                }
                String bindName = 'b' + (b++);
                binds.put(bindName, valuesByField.get(f));
                whereClauses.add(f + ' IN :' + bindName);
            }
            if (whereClauses.isEmpty()) {
                return;
            }
            Set<String> queryFields = new Set<String>(fields);
            queryFields.add('Id');
            String soql = 'SELECT ' + String.join(new List<String>(queryFields), ', ')
                + ' FROM ' + config.objectApiName()
                + ' WHERE ' + String.join(whereClauses, ' OR ');
            for (SObject rec : Database.queryWithBinds(soql, binds, AccessLevel.SYSTEM_MODE)) {
                Map<String, String> recValues = new Map<String, String>();
                for (String f : fields) {
                    Object v = rec.get(f);
                    recValues.put(f, v == null ? null : String.valueOf(v));
                }
                keys.addAll(keysFor(recValues));
            }
        }

        public void register(ImportRow row) {
            if (enabled()) {
                keys.addAll(keysFor(rowValues(row)));
            }
        }

        public Boolean matches(ImportRow row) {
            if (!enabled()) {
                return false;
            }
            for (String k : keysFor(rowValues(row))) {
                if (keys.contains(k)) {
                    return true;
                }
            }
            return false;
        }
    }

    // ==================== helpers ====================

    private static List<ImportRow> deserializeRows(String rowsJson) {
        try {
            return String.isBlank(rowsJson)
                ? new List<ImportRow>()
                : (List<ImportRow>) JSON.deserialize(rowsJson, List<ImportRow>.class);
        } catch (Exception e) {
            throw new AuraHandledException('Unable to parse the uploaded rows: ' + e.getMessage());
        }
    }

    private static void trimRow(ImportRow row) {
        if (row == null || row.otherFields == null) {
            return;
        }
        for (String key : new Set<String>(row.otherFields.keySet())) {
            String v = row.otherFields.get(key);
            if (v != null) {
                row.otherFields.put(key, v.trim());
            }
        }
    }

    private static List<Schema.FieldSetMember> fieldSetMembers(ImportObjectConfig config) {
        Schema.FieldSet fs = config.describeObject().fieldSets.getMap().get(config.fieldSetName());
        return fs == null ? new List<Schema.FieldSetMember>() : fs.getFields();
    }

    private static List<Schema.DescribeFieldResult> orderedFieldSetDescribes(ImportObjectConfig config) {
        List<Schema.DescribeFieldResult> out = new List<Schema.DescribeFieldResult>();
        Set<String> seen = new Set<String>();
        for (Schema.FieldSetMember member : fieldSetMembers(config)) {
            Schema.DescribeFieldResult dfr = member.getSObjectField().getDescribe();
            if (seen.add(dfr.getName().toLowerCase())) {
                out.add(dfr);
            }
        }
        return out;
    }

    // field-set members that are createable and of a convertible type, keyed by
    // lower-case API name, in field-set order.
    private static Map<String, Schema.DescribeFieldResult> buildConvertibleFieldMap(ImportObjectConfig config) {
        Map<String, Schema.DescribeFieldResult> convertible = new Map<String, Schema.DescribeFieldResult>();
        Set<String> excluded = lowerSet(config.templateExcludedFields());
        for (Schema.DescribeFieldResult dfr : orderedFieldSetDescribes(config)) {
            if (excluded.contains(dfr.getName().toLowerCase())) {
                continue;
            }
            if (dfr.isCreateable() && SUPPORTED_TYPES.contains(dfr.getType())) {
                convertible.put(dfr.getName().toLowerCase(), dfr);
            }
        }
        return convertible;
    }

    private static void putConverted(SObject record, Schema.DescribeFieldResult dfr, String value) {
        Schema.DisplayType t = dfr.getType();
        String name = dfr.getName();
        if (t == Schema.DisplayType.BOOLEAN) {
            record.put(name, parseBoolean(value));
        } else if (t == Schema.DisplayType.DOUBLE || t == Schema.DisplayType.CURRENCY || t == Schema.DisplayType.PERCENT) {
            record.put(name, Decimal.valueOf(value));
        } else if (t == Schema.DisplayType.INTEGER) {
            record.put(name, Integer.valueOf(value));
        } else if (t == Schema.DisplayType.DATE) {
            record.put(name, Date.valueOf(value));
        } else if (t == Schema.DisplayType.DATETIME) {
            record.put(name, Datetime.valueOf(value.replace('T', ' ')));
        } else if (t == Schema.DisplayType.REFERENCE) {
            record.put(name, Id.valueOf(value));
        } else {
            record.put(name, value);
        }
    }

    private static Boolean parseBoolean(String value) {
        String v = value.toLowerCase();
        if (v == 'true' || v == 'yes' || v == '1') return true;
        if (v == 'false' || v == 'no' || v == '0') return false;
        throw new TypeException('Not a boolean: ' + value);
    }

    private static String fieldLabel(Map<String, Schema.SObjectField> fieldMap, String apiName) {
        Schema.SObjectField sf = fieldMap.get(apiName);
        return sf == null ? apiName : sf.getDescribe().getLabel();
    }

    private static Set<String> lowerSet(Set<String> values) {
        Set<String> out = new Set<String>();
        if (values != null) {
            for (String v : values) {
                if (v != null) out.add(v.toLowerCase());
            }
        }
        return out;
    }
}