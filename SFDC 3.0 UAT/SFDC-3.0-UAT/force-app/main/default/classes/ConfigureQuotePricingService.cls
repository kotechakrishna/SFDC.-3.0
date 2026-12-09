/**
 * Reads and writes Quote Line Pricing records (Quote_Line_Pricing__c) for the Configure Quote screens.
 *
 * One object serves both pricing methods, told apart by Is_MOQ__c:
 *  - Is_MOQ__c = false : one record per quote line - decoration fields of the Product-Based screen;
 *  - Is_MOQ__c = true  : one record per MOQ column (MOQ_Number__c 1..n) of the MOQ screen.
 * Relationship: master-detail to Quote (sharing, delete with the quote) + lookup to QuoteLineItem
 * (a master-detail to QuoteLineItem is not allowed by Salesforce).
 *
 * The object is referenced dynamically, so this class compiles and deploys before the object
 * exists. Until then `isAvailable()` is false and the screens keep values for the session only.
 * All reads and writes run in USER_MODE.
 */
public with sharing class ConfigureQuotePricingService {

    public static final String OBJECT_NAME = 'Quote_Line_Pricing__c';
    public static final String QUOTE_FIELD = 'Quote__c';
    public static final String LINE_FIELD = 'Quote_Line_Item__c';
    /** Set once, by the screen that creates the record: MOQ screen = true, Product-Based screen = false. */
    public static final String MOQ_FLAG_FIELD = 'Is_MOQ__c';
    /** Always queried when the object exists (structure of the records). */
    private static final List<String> BASE_FIELDS = new List<String>{
        'Id', 'Quote_Line_Item__c', 'Is_MOQ__c', 'MOQ_Number__c'
    };

    public class PricingData {
        @AuraEnabled public Boolean available = false;
        @AuraEnabled public List<SObject> records = new List<SObject>();
        @AuraEnabled public List<String> missingFields = new List<String>();
        @AuraEnabled public List<String> editableFields = new List<String>();
    }

    public static SObjectType objectType() {
        return Schema.getGlobalDescribe().get(OBJECT_NAME);
    }

    public static Boolean isAvailable() {
        SObjectType t = objectType();
        return t != null && t.getDescribe().isAccessible();
    }

    /** Pricing records of the quote with the requested fields; unknown / unreadable fields are reported. */
    public static PricingData load(Id quoteId, List<String> fields) {
        PricingData data = new PricingData();
        SObjectType t = objectType();
        if (t == null || !t.getDescribe().isAccessible()) {
            data.missingFields = fields == null ? new List<String>() : fields;
            return data;
        }
        data.available = true;
        Set<String> resolved = PgpSchemaUtil.resolvePaths(t, fields, data.missingFields);
        resolved.addAll(PgpSchemaUtil.resolvePaths(t, BASE_FIELDS, null));
        data.records = Database.queryWithBinds(
            'SELECT ' + String.join(new List<String>(resolved), ', ') + ' FROM ' + OBJECT_NAME +
            ' WHERE ' + QUOTE_FIELD + ' = :quoteId', // the screen sorts (by line, MOQ flag, MOQ number)
            new Map<String, Object>{ 'quoteId' => quoteId },
            AccessLevel.USER_MODE
        );
        data.editableFields = PgpSchemaUtil.updateableFields(t, resolved);
        return data;
    }

    /**
     * Applies the screen's changes: JSON { "upserts": [ { field: value, ... } ], "deletes": [ Id ] }
     * (a record with "Id" is updated, without it is inserted). Every record must belong to `quoteId`; new records are
     * attached to the quote and must point at one of its lines. Runs inside the caller's savepoint.
     */
    public static void apply(Id quoteId, String changesJson) {
        if (String.isBlank(changesJson)) {
            return;
        }
        Map<String, Object> changes = (Map<String, Object>) JSON.deserializeUntyped(changesJson);
        List<Map<String, Object>> upserts = new List<Map<String, Object>>();
        for (Object o : changes.get('upserts') == null ? new List<Object>() : (List<Object>) changes.get('upserts')) {
            upserts.add((Map<String, Object>) o);
        }
        List<Id> deletes = new List<Id>();
        for (Object o : changes.get('deletes') == null ? new List<Object>() : (List<Object>) changes.get('deletes')) {
            deletes.add((Id) String.valueOf(o));
        }
        if (upserts.isEmpty() && deletes.isEmpty()) {
            return;
        }
        SObjectType t = objectType();
        if (t == null) {
            throw PgpSchemaUtil.auraError('Quote Line Pricing is not set up in this org yet.');
        }
        Map<String, SObjectField> fieldMap = PgpSchemaUtil.fieldMap(t);

        // ownership: existing records and referenced lines must belong to this quote
        Set<Id> existingIds = new Set<Id>(deletes);
        Set<Id> lineIds = new Set<Id>();
        for (Map<String, Object> rec : upserts) {
            if (rec.get('Id') != null) {
                existingIds.add((Id) String.valueOf(rec.get('Id')));
            }
            if (rec.get(LINE_FIELD) != null) {
                lineIds.add((Id) String.valueOf(rec.get(LINE_FIELD)));
            }
        }
        if (!existingIds.isEmpty()) {
            List<SObject> owned = Database.queryWithBinds(
                'SELECT Id FROM ' + OBJECT_NAME + ' WHERE Id IN :ids AND ' + QUOTE_FIELD + ' = :quoteId',
                new Map<String, Object>{ 'ids' => existingIds, 'quoteId' => quoteId },
                AccessLevel.USER_MODE
            );
            if (owned.size() != existingIds.size()) {
                throw PgpSchemaUtil.auraError('One or more pricing records do not belong to this quote.');
            }
        }
        if (!lineIds.isEmpty()) {
            Integer lines = [SELECT COUNT() FROM QuoteLineItem WHERE QuoteId = :quoteId AND Id IN :lineIds WITH USER_MODE];
            if (lines != lineIds.size()) {
                throw PgpSchemaUtil.auraError('Pricing refers to a line item of another quote.');
            }
        }

        List<SObject> toInsert = new List<SObject>();
        List<SObject> toUpdate = new List<SObject>();
        for (Map<String, Object> rec : upserts) {
            Boolean isNew = rec.get('Id') == null;
            SObject so = isNew ? t.newSObject() : t.newSObject((Id) String.valueOf(rec.get('Id')));
            for (String key : rec.keySet()) {
                if (key == 'Id' || key == QUOTE_FIELD) {
                    continue;
                }
                if (!isNew && (key == LINE_FIELD || key == MOQ_FLAG_FIELD)) {
                    continue; // a record never moves to another line, and its MOQ flag is fixed when it is created
                }
                SObjectField f = fieldMap.get(key);
                if (f == null) {
                    continue; // field not created yet - value stays on the screen only
                }
                so.put(f, coerce(f.getDescribe().getType(), rec.get(key)));
            }
            if (isNew) {
                so.put(QUOTE_FIELD, quoteId);
                toInsert.add(so);
            } else {
                toUpdate.add(so);
            }
        }
        List<SObject> toDelete = new List<SObject>();
        for (Id id : deletes) {
            toDelete.add(t.newSObject(id));
        }
        if (!toDelete.isEmpty()) {
            delete as user toDelete;
        }
        if (!toUpdate.isEmpty()) {
            update as user toUpdate;
        }
        if (!toInsert.isEmpty()) {
            insert as user toInsert;
        }
    }

    /** JSON values arrive as String / Decimal / Integer / Boolean; convert to the field's type. */
    @TestVisible
    private static Object coerce(Schema.DisplayType type, Object value) {
        if (value == null || (value instanceof String && String.isBlank((String) value))) {
            return null;
        }
        switch on type {
            when DOUBLE, CURRENCY, PERCENT, INTEGER, LONG {
                return Decimal.valueOf(String.valueOf(value));
            }
            when BOOLEAN {
                return value instanceof Boolean ? value : Boolean.valueOf(String.valueOf(value));
            }
            when REFERENCE, ID {
                return (Id) String.valueOf(value);
            }
            when else {
                return String.valueOf(value);
            }
        }
    }
}