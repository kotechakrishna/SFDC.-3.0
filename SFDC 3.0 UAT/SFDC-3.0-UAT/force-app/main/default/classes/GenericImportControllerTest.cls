/**
 * GenericImportControllerTest
 * ---------------------------
 * Framework-level coverage (registry, metadata, unknown config) plus the full
 * Competitor Import path: mandatory-field failures, Account/Lead name -> Id
 * resolution (exact, fuzzy, not found, ambiguous), Competitor Country value
 * check, Name + Associated Account + Associated Lead duplicate detection, and a bulk run.
 */
@isTest
private class GenericImportControllerTest {

    private static String firstActiveCompetitorCountry() {
        for (Schema.PicklistEntry pe : Competitor__c.Competitor_Country__c.getDescribe().getPicklistValues()) {
            if (pe.isActive()) {
                return pe.getValue();
            }
        }
        return null;
    }

    private static String firstActiveLeadSource() {
        for (Schema.PicklistEntry pe : Lead.LeadSource.getDescribe().getPicklistValues()) {
            if (pe.isActive()) {
                return pe.getValue();
            }
        }
        return null;
    }

    private static ImportRow competitorRow(Integer rowNumber, String name, String account, String lead, String country) {
        Map<String, String> fields = new Map<String, String>();
        if (String.isNotBlank(name)) fields.put('Name', name);
        if (String.isNotBlank(account)) fields.put('Associated_Account__c', account);
        if (String.isNotBlank(lead)) fields.put('Associated_Lead__c', lead);
        if (String.isNotBlank(country)) fields.put('Competitor_Country__c', country);
        ImportRow row = new ImportRow();
        row.rowNumber = rowNumber;
        row.otherFields = fields;
        return row;
    }

    private static GenericImportController.ImportSummary previewCompetitors(List<ImportRow> rows) {
        return GenericImportController.previewRecords('Competitor__c', JSON.serialize(rows));
    }
    private static GenericImportController.ImportSummary importCompetitors(List<ImportRow> rows) {
        return GenericImportController.importRecords('Competitor__c', JSON.serialize(rows));
    }

    @TestSetup
    static void setup() {
        insert new List<Account>{
            new Account(Name = 'Acme Widgets Inc', Country__c = 'IN'),
            new Account(Name = 'Globex Trading', Country__c = 'IN')
        };
        insert new Lead(
            FirstName = 'Comp', LastName = 'RefLead', Company = 'Ref Co',
            LeadSource = firstActiveLeadSource(), MobilePhone = '9100000001'
        );
    }

    // ---------------- framework ----------------

    @isTest
    static void testRegistryKnowsBothObjects() {
        Set<String> keys = ImportObjectConfig.registeredKeys();
        System.assert(keys.contains('Lead'));
        System.assert(keys.contains('Competitor__c'));
    }

    @isTest
    static void testUnknownConfigKeyThrows() {
        Boolean threw = false;
        try {
            GenericImportController.getImportMetadata('NotARealObject');
        } catch (Exception e) {
            threw = true;
        }
        System.assert(threw, 'An unknown config key must raise an error.');
    }

    @isTest
    static void testCompetitorMetadataFromFieldSet() {
        GenericImportController.ImportMetadata meta = GenericImportController.getImportMetadata('Competitor__c');
        System.assertEquals('Competitor', meta.objectLabel);
        Set<String> apiNames = new Set<String>();
        for (GenericImportController.ImportFieldInfo f : meta.fields) {
            apiNames.add(f.apiName.toLowerCase());
        }
        System.assert(apiNames.contains('associated_account__c'), 'Field set drives the column list.');
        System.assert(apiNames.contains('competitor_country__c'));
        System.assert(meta.mandatoryApiNames.contains('Name'));
        System.assert(meta.mandatoryApiNames.contains('Competitor_Country__c'));
        System.assert(!meta.mandatoryApiNames.contains('Associated_Account__c'), 'Associated Account is optional.');
        System.assert(!meta.mandatoryApiNames.contains('Associated_Lead__c'), 'Associated Lead is optional.');
    }

    // ---------------- Competitor: mandatory fields ----------------

    @isTest
    static void testCompetitorMissingMandatoryFieldsAllReported() {
        List<ImportRow> rows = new List<ImportRow>{ competitorRow(1, null, null, null, null) };

        Test.startTest();
        GenericImportController.ImportSummary summary = importCompetitors(rows);
        Test.stopTest();

        System.assertEquals(0, summary.successCount);
        System.assertEquals(1, summary.failureCount);
        String msg = summary.results[0].errorMessage;
        System.assert(msg.contains('Competitor Name is required') || msg.contains('Name is required'), msg);
        System.assert(msg.contains('Competitor Country is required'), msg);
        // Associated Account / Associated Lead are optional -> never reported as missing.
        System.assert(!msg.contains('Associated Account is required'), msg);
        System.assert(!msg.contains('Associated Lead is required'), msg);
    }

    @isTest
    static void testCompetitorImportsWithBlankAccountAndLead() {
        String country = firstActiveCompetitorCountry();
        List<ImportRow> rows = new List<ImportRow>{
            competitorRow(1, 'Rival NoRefs', null, null, country)
        };

        Test.startTest();
        GenericImportController.ImportSummary summary = importCompetitors(rows);
        Test.stopTest();

        System.assertEquals(1, summary.successCount, JSON.serialize(summary.results));
        Competitor__c created = [
            SELECT Associated_Account__c, Associated_Lead__c
            FROM Competitor__c WHERE Name = 'Rival NoRefs' LIMIT 1
        ];
        System.assertEquals(null, created.Associated_Account__c);
        System.assertEquals(null, created.Associated_Lead__c);
    }

    @isTest
    static void testCompetitorImportsWithOnlyAccountSet() {
        String country = firstActiveCompetitorCountry();
        List<ImportRow> rows = new List<ImportRow>{
            competitorRow(1, 'Rival AccOnly', 'Acme Widgets Inc', null, country)
        };

        Test.startTest();
        GenericImportController.ImportSummary summary = importCompetitors(rows);
        Test.stopTest();

        System.assertEquals(1, summary.successCount, JSON.serialize(summary.results));
        Competitor__c created = [
            SELECT Associated_Account__r.Name, Associated_Lead__c
            FROM Competitor__c WHERE Name = 'Rival AccOnly' LIMIT 1
        ];
        System.assertEquals('Acme Widgets Inc', created.Associated_Account__r.Name);
        System.assertEquals(null, created.Associated_Lead__c);
    }

    @isTest
    static void testCompetitorInvalidCountryValue() {
        Lead refLead = [SELECT Id FROM Lead LIMIT 1];
        List<ImportRow> rows = new List<ImportRow>{
            competitorRow(1, 'Rival A', 'Acme Widgets Inc', String.valueOf(refLead.Id), 'Narnia')
        };

        Test.startTest();
        GenericImportController.ImportSummary summary = importCompetitors(rows);
        Test.stopTest();

        System.assertEquals(0, summary.successCount);
        System.assert(summary.results[0].errorMessage.contains('Invalid Competitor Country value'),
            summary.results[0].errorMessage);
    }

    // ---------------- Competitor: reference resolution ----------------

    @isTest
    static void testCompetitorResolvesAccountAndLeadByName() {
        String country = firstActiveCompetitorCountry();
        List<ImportRow> rows = new List<ImportRow>{
            competitorRow(1, 'Rival Exact', 'Acme Widgets Inc', 'Comp RefLead', country)
        };

        Test.startTest();
        GenericImportController.ImportSummary summary = importCompetitors(rows);
        Test.stopTest();

        System.assertEquals(1, summary.successCount, JSON.serialize(summary.results));
        Competitor__c created = [SELECT Associated_Account__r.Name, Associated_Lead__r.Name FROM Competitor__c WHERE Name = 'Rival Exact' LIMIT 1];
        System.assertEquals('Acme Widgets Inc', created.Associated_Account__r.Name);
        System.assertEquals('Comp RefLead', created.Associated_Lead__r.Name);
    }

    @isTest
    static void testCompetitorResolvesAccountNameWithMinorTypo() {
        String country = firstActiveCompetitorCountry();
        Lead refLead = [SELECT Id FROM Lead LIMIT 1];
        List<ImportRow> rows = new List<ImportRow>{
            competitorRow(1, 'Rival Fuzzy', 'Acme Widgts Inc', String.valueOf(refLead.Id), country)
        };

        Test.startTest();
        GenericImportController.ImportSummary summary = importCompetitors(rows);
        Test.stopTest();

        System.assertEquals(1, summary.successCount, JSON.serialize(summary.results));
    }

    @isTest
    static void testCompetitorUnknownAccountNameFailsRow() {
        String country = firstActiveCompetitorCountry();
        Lead refLead = [SELECT Id FROM Lead LIMIT 1];
        List<ImportRow> rows = new List<ImportRow>{
            competitorRow(1, 'Rival Nope', 'Totally Nonexistent Holdings', String.valueOf(refLead.Id), country)
        };

        Test.startTest();
        GenericImportController.ImportSummary summary = importCompetitors(rows);
        Test.stopTest();

        System.assertEquals(0, summary.successCount);
        System.assert(summary.results[0].errorMessage.contains('was not found'), summary.results[0].errorMessage);
    }

    @isTest
    static void testCompetitorAmbiguousAccountNameFailsRowAndListsIds() {
        Account second = new Account(Name = 'Acme Widgets Inc', Country__c = 'IN'); // second account, same name
        insert second;
        Account first = [SELECT Id FROM Account WHERE Name = 'Acme Widgets Inc' AND Id != :second.Id LIMIT 1];
        String country = firstActiveCompetitorCountry();
        Lead refLead = [SELECT Id FROM Lead LIMIT 1];
        List<ImportRow> rows = new List<ImportRow>{
            competitorRow(1, 'Rival Ambi', 'Acme Widgets Inc', String.valueOf(refLead.Id), country)
        };

        Test.startTest();
        GenericImportController.ImportSummary summary = importCompetitors(rows);
        Test.stopTest();

        System.assertEquals(0, summary.successCount);
        String msg = summary.results[0].errorMessage;
        System.assert(msg.contains('matches 2 records'), msg);
        System.assert(msg.contains(String.valueOf(first.Id)) && msg.contains(String.valueOf(second.Id)), msg);
    }

    @isTest
    static void testCompetitorAmbiguousNameResolvedByIdSucceeds() {
        Account dup = new Account(Name = 'Acme Widgets Inc', Country__c = 'IN');
        insert dup;
        String country = firstActiveCompetitorCountry();
        Lead refLead = [SELECT Id FROM Lead LIMIT 1];
        // account given as an explicit Id even though the name is ambiguous
        List<ImportRow> rows = new List<ImportRow>{
            competitorRow(1, 'Rival ById', String.valueOf(dup.Id), String.valueOf(refLead.Id), country)
        };

        Test.startTest();
        GenericImportController.ImportSummary summary = importCompetitors(rows);
        Test.stopTest();

        System.assertEquals(1, summary.successCount, JSON.serialize(summary.results));
        System.assertEquals(dup.Id, [SELECT Associated_Account__c FROM Competitor__c WHERE Name = 'Rival ById' LIMIT 1].Associated_Account__c);
    }

    @isTest
    static void testCompetitorNonExistentLeadIdFailsRow() {
        Account acc = [SELECT Id FROM Account WHERE Name = 'Acme Widgets Inc' LIMIT 1];
        String country = firstActiveCompetitorCountry();
        // a well-formed Lead Id that does not exist in the org
        String ghostLeadId = '00Q000000000001';
        List<ImportRow> rows = new List<ImportRow>{
            competitorRow(1, 'Rival Ghost', String.valueOf(acc.Id), ghostLeadId, country)
        };

        Test.startTest();
        GenericImportController.ImportSummary summary = importCompetitors(rows);
        Test.stopTest();

        System.assertEquals(0, summary.successCount);
        System.assert(summary.results[0].errorMessage.contains('does not exist'), summary.results[0].errorMessage);
    }

    @isTest
    static void testCompetitorWrongObjectIdInLeadColumnFailsRow() {
        Account acc = [SELECT Id FROM Account WHERE Name = 'Acme Widgets Inc' LIMIT 1];
        String country = firstActiveCompetitorCountry();
        // an Account Id pasted into the Associated Lead column
        List<ImportRow> rows = new List<ImportRow>{
            competitorRow(1, 'Rival WrongId', String.valueOf(acc.Id), String.valueOf(acc.Id), country)
        };

        Test.startTest();
        GenericImportController.ImportSummary summary = importCompetitors(rows);
        Test.stopTest();

        System.assertEquals(0, summary.successCount);
        System.assert(summary.results[0].errorMessage.contains('is not a valid Associated Lead ID'), summary.results[0].errorMessage);
    }

    // ---------------- Competitor: duplicate detection (Name + Associated Account + Associated Lead) ----------------

    @isTest
    static void testCompetitorDuplicateNameUnderSameAccountIsFlagged() {
        Account acc = [SELECT Id FROM Account WHERE Name = 'Acme Widgets Inc' LIMIT 1];
        Lead refLead = [SELECT Id FROM Lead LIMIT 1];
        String country = firstActiveCompetitorCountry();
        insert new Competitor__c(Name = 'DupRival', Associated_Account__c = acc.Id, Associated_Lead__c = refLead.Id, Competitor_Country__c = country);

        List<ImportRow> rows = new List<ImportRow>{
            competitorRow(1, 'DupRival', 'Acme Widgets Inc', String.valueOf(refLead.Id), country),
            competitorRow(2, 'DupRival', 'Globex Trading', String.valueOf(refLead.Id), country)
        };

        Test.startTest();
        GenericImportController.ImportSummary preview = previewCompetitors(rows);
        Test.stopTest();

        System.assertEquals('Duplicate Record', findRow(preview, 1).status, 'Same name + same account + same lead = duplicate.');
        System.assertEquals('Valid', findRow(preview, 2).status, 'Same name, different account = not a duplicate.');
    }

    @isTest
    static void testCompetitorSameNameAndAccountDifferentLeadIsNotDuplicate() {
        Account acc = [SELECT Id FROM Account WHERE Name = 'Acme Widgets Inc' LIMIT 1];
        Lead leadA = [SELECT Id FROM Lead LIMIT 1];
        Lead leadB = new Lead(
            FirstName = 'Comp', LastName = 'SecondLead', Company = 'Ref Co 2',
            LeadSource = firstActiveLeadSource(), MobilePhone = '9100000002'
        );
        insert leadB;
        String country = firstActiveCompetitorCountry();
        insert new Competitor__c(Name = 'SharedRival', Associated_Account__c = acc.Id, Associated_Lead__c = leadA.Id, Competitor_Country__c = country);

        List<ImportRow> rows = new List<ImportRow>{
            // same Name + same Account, but a different Lead -> not a duplicate
            competitorRow(1, 'SharedRival', 'Acme Widgets Inc', String.valueOf(leadB.Id), country),
            // exact 3-way match -> duplicate
            competitorRow(2, 'SharedRival', 'Acme Widgets Inc', String.valueOf(leadA.Id), country)
        };

        Test.startTest();
        GenericImportController.ImportSummary preview = previewCompetitors(rows);
        Test.stopTest();

        System.assertEquals('Valid', findRow(preview, 1).status, 'Same name + account, different lead = not a duplicate.');
        System.assertEquals('Duplicate Record', findRow(preview, 2).status, 'Exact name + account + lead match = duplicate.');
    }

    @isTest
    static void testCompetitorCreateAnywayOverridesDuplicate() {
        Account acc = [SELECT Id FROM Account WHERE Name = 'Acme Widgets Inc' LIMIT 1];
        Lead refLead = [SELECT Id FROM Lead LIMIT 1];
        String country = firstActiveCompetitorCountry();
        insert new Competitor__c(Name = 'OverrideRival', Associated_Account__c = acc.Id, Associated_Lead__c = refLead.Id, Competitor_Country__c = country);

        ImportRow row = competitorRow(1, 'OverrideRival', 'Acme Widgets Inc', String.valueOf(refLead.Id), country);
        row.duplicateAction = 'CreateAnyway';

        Test.startTest();
        GenericImportController.ImportSummary summary = importCompetitors(new List<ImportRow>{ row });
        Test.stopTest();

        System.assertEquals(1, summary.successCount);
        System.assertEquals(2, [SELECT COUNT() FROM Competitor__c WHERE Name = 'OverrideRival']);
    }

    // ---------------- Competitor: bulk ----------------

    @isTest
    static void testCompetitorBulkImport() {
        Lead refLead = [SELECT Id FROM Lead LIMIT 1];
        String leadId = String.valueOf(refLead.Id);
        String country = firstActiveCompetitorCountry();
        List<ImportRow> rows = new List<ImportRow>();
        for (Integer i = 0; i < 200; i++) {
            rows.add(competitorRow(i, 'BulkRival ' + i, 'Acme Widgets Inc', leadId, country));
        }

        Test.startTest();
        GenericImportController.ImportSummary summary = importCompetitors(rows);
        Test.stopTest();

        System.assertEquals(200, summary.totalRecords);
        System.assertEquals(200, summary.successCount);
        System.assertEquals(200, [SELECT COUNT() FROM Competitor__c WHERE Name LIKE 'BulkRival %']);
    }

    private static GenericImportController.ImportResult findRow(GenericImportController.ImportSummary summary, Integer rowNumber) {
        for (GenericImportController.ImportResult r : summary.results) {
            if (r.rowNumber == rowNumber) {
                return r;
            }
        }
        return null;
    }
}