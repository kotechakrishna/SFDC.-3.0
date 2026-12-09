/**
 * CompetitorImportConfig
 * ----------------------
 * Competitor__c rules for the generic import framework.
 *
 *  - Field set `Competitor_Records` is the single source of truth for the
 *    sample template and CSV header mapping.
 *  - Mandatory: Name, Competitor_Country__c only. Associated Account and
 *    Associated Lead are OPTIONAL — a blank value never fails the row, and there
 *    is no custom mandatory validation for either. Neither is a unique key:
 *    many Competitors may share an Account or a Lead, and either may be blank.
 *  - Associated Account / Associated Lead columns accept a Salesforce record Id
 *    OR a record Name (when provided):
 *      * an Id is validated (right object type, record exists) and used as-is;
 *      * a Name is resolved (exact, then unambiguous fuzzy) against the org via
 *        one bulk query per field in prepareContext.
 *    Account and Lead names are NOT unique in Salesforce, so when a Name matches
 *    more than one record the row Fails with a message listing the candidate Ids
 *    — the importer never guesses. Put the specific Id in the column to fix it.
 *  - Duplicate rule: same Name under the same Associated Account AND the same
 *    Associated Lead. Neither relationship field is a unique key on its own —
 *    many Competitors may share a Lead or an Account.
 */
public with sharing class CompetitorImportConfig extends ImportObjectConfig {

    public override String objectApiName() { return 'Competitor__c'; }
    public override String fieldSetName() { return 'Competitor_Records'; }

    public override List<String> mandatoryFields() {
        // Associated_Account__c / Associated_Lead__c are intentionally NOT here:
        // both are optional and a blank value must not fail the row.
        return new List<String>{ 'Name', 'Competitor_Country__c' };
    }

    public override Map<String, String> headerAliases() {
        return new Map<String, String>{
            'account' => 'Associated_Account__c',
            'associatedaccount' => 'Associated_Account__c',
            'lead' => 'Associated_Lead__c',
            'associatedlead' => 'Associated_Lead__c'
        };
    }

    public override List<String> duplicateMatchFields() {
        return new List<String>{ 'Name', 'Associated_Account__c', 'Associated_Lead__c' };
    }
    public override Boolean duplicateMatchComposite() { return true; }

    // ---------------- context: resolve Account / Lead references ----------------

    public override void prepareContext(ImportContext ctx) {
        Set<String> accountNames = new Set<String>();
        Set<String> accountPrefixes = new Set<String>();
        Set<Id> accountIds = new Set<Id>();
        Set<String> leadNames = new Set<String>();
        Set<String> leadPrefixes = new Set<String>();
        Set<Id> leadIds = new Set<Id>();
        for (ImportRow row : ctx.rows) {
            collectReference(accountNames, accountPrefixes, accountIds, row.get('Associated_Account__c'), Account.SObjectType);
            collectReference(leadNames, leadPrefixes, leadIds, row.get('Associated_Lead__c'), Lead.SObjectType);
        }

        Map<String, String> accountByKey = new Map<String, String>();
        Map<String, List<String>> accountCandidates = new Map<String, List<String>>();
        Set<String> accountValidIds = new Set<String>();
        for (SObject acc : queryReferences('Account', accountNames, accountPrefixes, accountIds)) {
            Id recordId = (Id) acc.get('Id');
            indexRecord(accountByKey, accountCandidates, (String) acc.get('Name'), recordId);
            if (accountIds.contains(recordId)) {
                accountValidIds.add(String.valueOf(recordId));
            }
        }

        Map<String, String> leadByKey = new Map<String, String>();
        Map<String, List<String>> leadCandidates = new Map<String, List<String>>();
        Set<String> leadValidIds = new Set<String>();
        for (SObject ld : queryReferences('Lead', leadNames, leadPrefixes, leadIds)) {
            Id recordId = (Id) ld.get('Id');
            indexRecord(leadByKey, leadCandidates, (String) ld.get('Name'), recordId);
            if (leadIds.contains(recordId)) {
                leadValidIds.add(String.valueOf(recordId));
            }
        }

        ctx.bag.put('accountByKey', accountByKey);
        ctx.bag.put('accountCandidates', accountCandidates);
        ctx.bag.put('accountValidIds', accountValidIds);
        ctx.bag.put('leadByKey', leadByKey);
        ctx.bag.put('leadCandidates', leadCandidates);
        ctx.bag.put('leadValidIds', leadValidIds);
        ctx.bag.put('countryValues', activePicklistValues(Competitor__c.Competitor_Country__c));
    }

    // One query per referenced object: exact Name matches, exact Id matches, plus
    // anything whose Name starts with the first word of an uploaded value, so a
    // minor typo ("Acme Widgts") still has "Acme Widgets Inc" in the fuzzy pool.
    private List<SObject> queryReferences(String objectApiName, Set<String> names, Set<String> prefixes, Set<Id> ids) {
        if (names.isEmpty() && prefixes.isEmpty() && ids.isEmpty()) {
            return new List<SObject>();
        }
        Map<String, Object> binds = new Map<String, Object>{ 'names' => names, 'ids' => ids };
        List<String> clauses = new List<String>{ 'Name IN :names', 'Id IN :ids' };
        Integer i = 0;
        for (String prefix : prefixes) {
            binds.put('p' + i, prefix + '%');
            clauses.add('Name LIKE :p' + i);
            i++;
        }
        String soql = 'SELECT Id, Name FROM ' + objectApiName + ' WHERE ' + String.join(clauses, ' OR ') + ' LIMIT 2000';
        return Database.queryWithBinds(soql, binds, AccessLevel.SYSTEM_MODE);
    }

    private void collectReference(Set<String> names, Set<String> prefixes, Set<Id> ids, String value, Schema.SObjectType expected) {
        if (String.isBlank(value)) {
            return;
        }
        String trimmed = value.trim();
        if (looksLikeId(trimmed)) {
            // Real Id -> validate its existence in prepareContext; a wrong-object
            // Id is reported per row in resolveReference.
            if (idType(trimmed) == expected) {
                ids.add(Id.valueOf(trimmed));
            }
            return;
        }
        names.add(trimmed);
        String firstToken = trimmed.split('\\s+')[0];
        if (firstToken.length() >= 3) {
            prefixes.add(firstToken);
        }
    }

    // Record all Ids seen for a normalized name key; keep the first as the
    // "resolved" value. size() > 1 for a key => that name is ambiguous.
    private void indexRecord(Map<String, String> byKey, Map<String, List<String>> candidates, String name, Id recordId) {
        String key = ImportFuzzyMatcher.normalizeKey(name);
        String idStr = String.valueOf(recordId);
        if (!candidates.containsKey(key)) {
            candidates.put(key, new List<String>());
        }
        if (!candidates.get(key).contains(idStr)) {
            candidates.get(key).add(idStr);
        }
        if (!byKey.containsKey(key)) {
            byKey.put(key, idStr);
        }
    }

    private Boolean looksLikeId(String value) {
        try {
            Id.valueOf(value.trim());
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    private Schema.SObjectType idType(String value) {
        try {
            return Id.valueOf(value.trim()).getSObjectType();
        } catch (Exception e) {
            return null;
        }
    }

    // ---------------- normalize: write resolved Ids back onto the row ----------------

    public override void normalizeRow(ImportRow row, ImportContext ctx) {
        resolveReference(row, ctx, 'Associated_Account__c', 'accountByKey', 'accountCandidates', 'accountValidIds', 'Associated Account', Account.SObjectType);
        resolveReference(row, ctx, 'Associated_Lead__c', 'leadByKey', 'leadCandidates', 'leadValidIds', 'Associated Lead', Lead.SObjectType);
    }

    private void resolveReference(
        ImportRow row, ImportContext ctx, String field,
        String mapKey, String candidatesKey, String validIdsKey,
        String label, Schema.SObjectType expected
    ) {
        String raw = row.get(field);
        if (String.isBlank(raw)) {
            return;
        }
        raw = raw.trim();

        if (looksLikeId(raw)) {
            if (idType(raw) != expected) {
                row.put(field, '');
                ctx.addFieldError(row.rowNumber, field, '"' + raw + '" is not a valid ' + label + ' ID.');
                return;
            }
            Set<String> validIds = (Set<String>) ctx.bag.get(validIdsKey);
            if (validIds == null || !validIds.contains(String.valueOf(Id.valueOf(raw)))) {
                row.put(field, '');
                ctx.addFieldError(row.rowNumber, field, label + ' with ID "' + raw + '" does not exist.');
                return;
            }
            row.put(field, raw);
            return;
        }

        String key = ImportFuzzyMatcher.normalizeKey(raw);
        Map<String, List<String>> candidates = (Map<String, List<String>>) ctx.bag.get(candidatesKey);
        Map<String, String> byKey = (Map<String, String>) ctx.bag.get(mapKey);

        if (candidates.containsKey(key) && candidates.get(key).size() > 1) {
            row.put(field, '');
            ctx.addFieldError(row.rowNumber, field,
                label + ' "' + raw + '" matches ' + candidates.get(key).size()
                + ' records. Put the specific ' + label + ' ID in this column instead (one of: '
                + String.join(candidates.get(key), ', ') + ').');
            return;
        }

        String resolved = byKey.get(key);
        if (String.isBlank(resolved)) {
            resolved = ImportFuzzyMatcher.bestUnambiguousMatch(raw, byKey);
        }
        if (String.isNotBlank(resolved)) {
            row.put(field, resolved);
        } else {
            row.put(field, '');
            ctx.addFieldError(row.rowNumber, field, label + ' "' + raw + '" was not found.');
        }
    }

    // ---------------- validation ----------------

    public override List<String> extraValidations(ImportRow row, ImportContext ctx) {
        List<String> errors = new List<String>();
        String country = row.get('Competitor_Country__c');
        Set<String> countryValues = (Set<String>) ctx.bag.get('countryValues');
        if (String.isNotBlank(country) && !countryValues.contains(country)) {
            errors.add('Invalid Competitor Country value: "' + country + '".');
        }

        // Associated Account / Associated Lead are optional: a blank cell is fine
        // and produces no error in resolveReference. But a value that WAS supplied
        // and could not be resolved (unknown name, ambiguous name, wrong-object Id,
        // non-existent Id) still fails the row -- surface that here since neither
        // field is mandatory and the engine only auto-reports missing mandatory ones.
        for (String refField : new List<String>{ 'Associated_Account__c', 'Associated_Lead__c' }) {
            String refError = ctx.fieldError(row.rowNumber, refField);
            if (String.isNotBlank(refError)) {
                errors.add(refError);
            }
        }
        return errors;
    }
}