@isTest
private class AccountImportExportControllerTest {

    private static AccountImportExportController.AccountUpdateRow buildRow(Map<String, String> fieldValues) {
        AccountImportExportController.AccountUpdateRow row = new AccountImportExportController.AccountUpdateRow();
        row.fieldValues = fieldValues;
        return row;
    }

    private static AccountImportExportController.ExportField findField(
        List<AccountImportExportController.ExportField> fields, String apiName
    ) {
        for (AccountImportExportController.ExportField f : fields) {
            if (f.apiName == apiName) {
                return f;
            }
        }
        return null;
    }

    @isTest
    static void testSuccessfulUpdateTouchesOnlyTargetAccount() {
        Account target = new Account(Country__c = 'IN', Name = 'Target Co');
        Account other = new Account(Country__c = 'IN', Name = 'Untouched Co', Mobile__c = '0000000000');
        insert new List<Account>{ target, other };

        Map<String, String> fields = new Map<String, String>{
            'Mobile__c' => '5551234567',
            'Address_Line_1__c' => '123 Main St',
            'City__c' => 'Dubai',
            'VAT_Exemption__c' => 'true',
            'Line_of_Credit_Requested__c' => '15000.50',
            'Document_Expiry_Date__c' => Date.newInstance(2026, 12, 31).format() // Date.parse needs the user's locale format
        };

        Test.startTest();
        AccountImportExportController.AccountUpdateResult result =
            AccountImportExportController.updateAccountFromCsv(target.Id, JSON.serialize(buildRow(fields)));
        Test.stopTest();

        System.assertEquals(true, result.success, '' + result.errorMessage);
        System.assertEquals('Target Co', result.accountName);
        System.assertEquals(6, result.updatedFieldCount);

        Account updated = [
            SELECT Name, Mobile__c, Address_Line_1__c, City__c, VAT_Exemption__c,
                   Line_of_Credit_Requested__c, Document_Expiry_Date__c
            FROM Account
            WHERE Id = :target.Id
        ];
        System.assertEquals('5551234567', updated.Mobile__c);
        System.assertEquals('123 Main St', updated.Address_Line_1__c);
        System.assertEquals(true, updated.VAT_Exemption__c);
        System.assertEquals(15000.50, updated.Line_of_Credit_Requested__c);
        System.assertEquals(Date.newInstance(2026, 12, 31), updated.Document_Expiry_Date__c);

        // The other Account on the same upload must never be touched — the
        // CSV can only ever update the record identified by accountId.
        Account untouched = [SELECT Mobile__c FROM Account WHERE Id = :other.Id];
        System.assertEquals('0000000000', untouched.Mobile__c);
    }

    @isTest
    static void testBlankValuesLeaveExistingFieldsUnchanged() {
        Account target = new Account(Country__c = 'IN', Name = 'Keep My Data Co', City__c = 'Original City');
        insert target;

        Map<String, String> fields = new Map<String, String>{
            'Name' => '   ',
            'City__c' => '',
            'Mobile__c' => '5551112222'
        };

        Test.startTest();
        AccountImportExportController.AccountUpdateResult result =
            AccountImportExportController.updateAccountFromCsv(target.Id, JSON.serialize(buildRow(fields)));
        Test.stopTest();

        System.assertEquals(true, result.success);
        System.assertEquals(1, result.updatedFieldCount);

        Account unchanged = [SELECT Name, City__c, Mobile__c FROM Account WHERE Id = :target.Id];
        System.assertEquals('Keep My Data Co', unchanged.Name);
        System.assertEquals('Original City', unchanged.City__c);
        System.assertEquals('5551112222', unchanged.Mobile__c);
    }

    @isTest
    static void testInvalidTypedValuesBlockUpdate() {
        Account target = new Account(Country__c = 'IN', Name = 'Bad Data Co', City__c = 'Original City');
        insert target;

        Map<String, String> fields = new Map<String, String>{
            'City__c' => 'New City',
            'VAT_Exemption__c' => 'not-a-boolean',
            'Line_of_Credit_Requested__c' => 'not-a-number',
            'Document_Expiry_Date__c' => 'not-a-date'
        };

        Test.startTest();
        AccountImportExportController.AccountUpdateResult result =
            AccountImportExportController.updateAccountFromCsv(target.Id, JSON.serialize(buildRow(fields)));
        Test.stopTest();

        System.assertEquals(false, result.success);
        System.assert(result.errorMessage.contains('Invalid checkbox value'));
        System.assert(result.errorMessage.contains('Invalid number'));
        System.assert(result.errorMessage.contains('Invalid date'));

        // Nothing should have been applied — including the one otherwise-valid field.
        Account unchanged = [SELECT City__c FROM Account WHERE Id = :target.Id];
        System.assertEquals('Original City', unchanged.City__c);
    }

    @isTest
    static void testUnknownFieldsAreIgnoredButValidOnesApply() {
        Account target = new Account(Country__c = 'IN', Name = 'Ignore Extra Fields Co');
        insert target;

        Map<String, String> fields = new Map<String, String>{
            'Mobile__c' => '5559998888',
            'Not_A_Real_Field__c' => 'whatever'
        };

        Test.startTest();
        AccountImportExportController.AccountUpdateResult result =
            AccountImportExportController.updateAccountFromCsv(target.Id, JSON.serialize(buildRow(fields)));
        Test.stopTest();

        System.assertEquals(true, result.success);
        System.assertEquals(1, result.updatedFieldCount);

        Account updated = [SELECT Mobile__c FROM Account WHERE Id = :target.Id];
        System.assertEquals('5559998888', updated.Mobile__c);
    }

    @isTest
    static void testNoRecognizedFieldsReturnsError() {
        Account target = new Account(Country__c = 'IN', Name = 'Empty Upload Co');
        insert target;

        Test.startTest();
        AccountImportExportController.AccountUpdateResult resultNull =
            AccountImportExportController.updateAccountFromCsv(target.Id, null);
        AccountImportExportController.AccountUpdateResult resultEmptyMap =
            AccountImportExportController.updateAccountFromCsv(target.Id, JSON.serialize(buildRow(new Map<String, String>())));
        AccountImportExportController.AccountUpdateResult resultOnlyUnknown =
            AccountImportExportController.updateAccountFromCsv(
                target.Id, JSON.serialize(buildRow(new Map<String, String>{ 'Not_A_Real_Field__c' => 'x' })));
        Test.stopTest();

        System.assertEquals(false, resultNull.success);
        System.assertEquals(false, resultEmptyMap.success);
        System.assertEquals(false, resultOnlyUnknown.success);
    }

    @isTest
    static void testInvalidAccountIdThrows() {
        Account target = new Account(Country__c = 'IN', Name = 'Some Co');
        insert target;
        // A well-formed Id of the wrong SObject type must be rejected.
        Id contactLikeId = UserInfo.getUserId();

        Test.startTest();
        Boolean threwForNull = false;
        Boolean threwForWrongType = false;
        try {
            AccountImportExportController.updateAccountFromCsv(null, JSON.serialize(buildRow(new Map<String, String>{ 'Mobile__c' => '123' })));
        } catch (AuraHandledException e) {
            threwForNull = true;
        }
        try {
            AccountImportExportController.updateAccountFromCsv(contactLikeId, JSON.serialize(buildRow(new Map<String, String>{ 'Mobile__c' => '123' })));
        } catch (AuraHandledException e) {
            threwForWrongType = true;
        }
        Test.stopTest();

        System.assertEquals(true, threwForNull);
        System.assertEquals(true, threwForWrongType);
    }

    @isTest
    static void testStandardFieldsCanBeUpdated() {
        Account target = new Account(Country__c = 'IN', Name = 'Standard Fields Co');
        insert target;

        Map<String, String> fields = new Map<String, String>{
            'Type' => 'Customer - Direct',
            'Phone' => '5551239999',
            'Address_Line_2__c' => 'Industrial Estate',
            'Address_Line_3__c' => 'Makarpura',
            'House_Number__c' => '12'
        };

        Test.startTest();
        AccountImportExportController.AccountUpdateResult result =
            AccountImportExportController.updateAccountFromCsv(target.Id, JSON.serialize(buildRow(fields)));
        Test.stopTest();

        System.assertEquals(true, result.success, '' + result.errorMessage);
        System.assertEquals(5, result.updatedFieldCount);

        Account updated = [
            SELECT Type, Phone, Address_Line_2__c, Address_Line_3__c, House_Number__c
            FROM Account
            WHERE Id = :target.Id
        ];
        System.assertEquals('Customer - Direct', updated.Type);
        System.assertEquals('5551239999', updated.Phone);
        System.assertEquals('Industrial Estate', updated.Address_Line_2__c);
        System.assertEquals('Makarpura', updated.Address_Line_3__c);
        System.assertEquals('12', updated.House_Number__c);
    }

    @isTest
    static void testRetiredFieldsAreIgnored() {
        // Old / no-longer-shown fields left UPDATABLE_FIELDS: a CSV that still
        // carries them is ignored for those columns, current fields still import.
        Account target = new Account(Country__c = 'IN', Name = 'Retired Fields Co');
        insert target;

        Map<String, String> fields = new Map<String, String>{
            'Street__c' => 'old street',
            'State__c' => 'old state',
            'Region2__c' => 'old region',
            'BillingStreet' => '1 Billing Way',
            'Description' => 'old description',
            'Mobile__c' => '5550003333'
        };

        Test.startTest();
        AccountImportExportController.AccountUpdateResult result =
            AccountImportExportController.updateAccountFromCsv(target.Id, JSON.serialize(buildRow(fields)));
        Test.stopTest();

        System.assertEquals(true, result.success, '' + result.errorMessage);
        System.assertEquals(1, result.updatedFieldCount, 'Only Mobile__c is applied');
        Account saved = [SELECT Street__c, State__c, Region2__c, BillingStreet, Description, Mobile__c FROM Account WHERE Id = :target.Id];
        System.assertEquals(null, saved.Street__c);
        System.assertEquals(null, saved.State__c);
        System.assertEquals(null, saved.Region2__c);
        System.assertEquals(null, saved.BillingStreet);
        System.assertEquals(null, saved.Description);
        System.assertEquals('5550003333', saved.Mobile__c);
    }

    @isTest
    static void testSapAndRecordTypeFieldsCannotBeUpdatedViaCsv() {
        // AccountNumber ("SAP Code"), Record_Type_Name__c, and SAP_Error__c
        // are all set by the SAP integration sync, not by users, so they're
        // excluded from UPDATABLE_FIELDS on purpose (see the comment above
        // that Set). An attempted change to any of them is silently ignored,
        // exactly like any other field outside the allow-list, while the
        // rest of the row still applies.
        Account target = new Account(Country__c = 'IN', Name = 'SAP Synced Co', AccountNumber = 'SAP-0001');
        insert target;
        // Record_Type_Name__c auto-populates from a default-value formula
        // ($RecordType.Name) on insert, so its "unchanged" value isn't
        // null — capture whatever it was set to and assert against that.
        Account original = [SELECT Record_Type_Name__c FROM Account WHERE Id = :target.Id];

        Map<String, String> fields = new Map<String, String>{
            'AccountNumber' => 'Attempted-New-Code',
            'Record_Type_Name__c' => 'Attempted New Type',
            'SAP_Error__c' => 'Attempted Error Text',
            'Mobile__c' => '5550002222'
        };

        Test.startTest();
        AccountImportExportController.AccountUpdateResult result =
            AccountImportExportController.updateAccountFromCsv(target.Id, JSON.serialize(buildRow(fields)));
        Test.stopTest();

        System.assertEquals(true, result.success);
        System.assertEquals(1, result.updatedFieldCount);

        Account unchanged = [SELECT AccountNumber, Record_Type_Name__c, SAP_Error__c, Mobile__c FROM Account WHERE Id = :target.Id];
        System.assertEquals('SAP-0001', unchanged.AccountNumber);
        System.assertEquals(original.Record_Type_Name__c, unchanged.Record_Type_Name__c);
        System.assertEquals(null, unchanged.SAP_Error__c);
        System.assertEquals('5550002222', unchanged.Mobile__c);
    }

    @isTest
    static void testNameCannotBeUpdatedViaCsv() {
        // Name is excluded from UPDATABLE_FIELDS on purpose — this is the
        // server-side enforcement of the same rule the LWC enforces
        // client-side, so it holds even if the client-side guard were ever
        // bypassed. An attempted Name change is silently ignored, exactly
        // like any other field outside the allow-list, while the rest of the
        // row still applies.
        Account target = new Account(Country__c = 'IN', Name = 'Original Name Co');
        insert target;

        Map<String, String> fields = new Map<String, String>{
            'Name' => 'Attempted New Name',
            'Mobile__c' => '5550001111'
        };

        Test.startTest();
        AccountImportExportController.AccountUpdateResult result =
            AccountImportExportController.updateAccountFromCsv(target.Id, JSON.serialize(buildRow(fields)));
        Test.stopTest();

        System.assertEquals(true, result.success);
        System.assertEquals(1, result.updatedFieldCount);

        Account unchanged = [SELECT Name, Mobile__c FROM Account WHERE Id = :target.Id];
        System.assertEquals('Original Name Co', unchanged.Name);
        System.assertEquals('5550001111', unchanged.Mobile__c);
    }

    @isTest
    static void testParentAccountCanBeUpdatedAndIsExported() {
        // Record types are set explicitly: the ParentId lookup filter depends on them
        Account parent = new Account(Country__c = 'IN', Name = 'Parent HQ Co',
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Parent_Entity').getRecordTypeId());
        insert parent;
        Account child = new Account(Country__c = 'IN', Name = 'Child Branch Co',
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId());
        insert child;

        AccountImportExportController.AccountUpdateResult result = AccountImportExportController.updateAccountFromCsv(
            child.Id, JSON.serialize(buildRow(new Map<String, String>{ 'ParentId' => parent.Id }))
        );
        System.assertEquals(true, result.success);

        Test.startTest();
        AccountImportExportController.AccountExportResult exported = AccountImportExportController.exportAccountDetail(child.Id);
        Test.stopTest();

        AccountImportExportController.ExportField parentField = findField(exported.fields, 'ParentId');
        System.assertNotEquals(null, parentField);
        System.assertEquals(parent.Id, Id.valueOf(parentField.value));
    }

    @isTest
    static void testExportAccountDetail() {
        Account acc = new Account(Country__c = 'IN', Name = 'Export Test Co', Mobile__c = '5559876543', City__c = 'Sharjah');
        insert acc;

        Test.startTest();
        AccountImportExportController.AccountExportResult exported = AccountImportExportController.exportAccountDetail(acc.Id);
        Test.stopTest();

        System.assertEquals('Export Test Co', exported.accountName);
        System.assertNotEquals(null, exported.fieldSetLabel);
        System.assert(!exported.fields.isEmpty());

        AccountImportExportController.ExportField mobileField = findField(exported.fields, 'Mobile__c');
        AccountImportExportController.ExportField cityField = findField(exported.fields, 'City__c');
        System.assertNotEquals(null, mobileField);
        System.assertEquals('5559876543', mobileField.value);
        System.assertNotEquals(null, cityField);
        System.assertEquals('Sharjah', cityField.value);
    }

    @isTest
    static void testExportReturnsPicklistLabelNotStoredValue() {
        // Country__c stores the option value ("IN") but the PDF should show
        // its label ("India") — a plain SOQL query returns the stored value,
        // so exportAccountDetail must use toLabel() for picklist fields.
        Account acc = new Account(Country__c = 'IN', Name = 'Picklist Label Co');
        insert acc;

        Test.startTest();
        AccountImportExportController.AccountExportResult exported = AccountImportExportController.exportAccountDetail(acc.Id);
        Test.stopTest();

        AccountImportExportController.ExportField countryField = findField(exported.fields, 'Country__c');
        System.assertNotEquals(null, countryField);
        System.assertEquals('India', countryField.value);
        // Retired fields are no longer in the export field set
        for (String retired : new List<String>{ 'Street__c', 'Region__c', 'Region2__c', 'State__c', 'Partner_Function_Grouping__c' }) {
            System.assertEquals(null, findField(exported.fields, retired), retired + ' is no longer exported');
        }
    }

    @isTest
    static void testExportFieldTypesAndValuesAreMappedCorrectly() {
        Account acc = new Account(
            Name = 'Type Mapping Co',
            Country__c = 'IN',
            VAT_Exemption__c = true,
            Line_of_Credit_Requested__c = 2500.75,
            Document_Expiry_Date__c = Date.newInstance(2027, 3, 15)
        );
        insert acc;

        Test.startTest();
        AccountImportExportController.AccountExportResult exported = AccountImportExportController.exportAccountDetail(acc.Id);
        Test.stopTest();

        AccountImportExportController.ExportField vatExemption = findField(exported.fields, 'VAT_Exemption__c');
        AccountImportExportController.ExportField creditAmount = findField(exported.fields, 'Line_of_Credit_Requested__c');
        AccountImportExportController.ExportField expiry = findField(exported.fields, 'Document_Expiry_Date__c');

        System.assertEquals('boolean', vatExemption.fieldType);
        System.assertEquals('true', vatExemption.value);

        System.assertEquals('number', creditAmount.fieldType);
        System.assertEquals('2500.75', creditAmount.value);

        System.assertNotEquals(null, expiry.value);
    }

    @isTest
    static void testRetiredCreditColumnsAreIgnoredWhileLineOfCreditRequestedImports() { // AC8
        // Credit_Line_Required/Recommended/Consumed/Available/Actual left UPDATABLE_FIELDS (retired, relabelled "(Old)"):
        // a CSV that still carries those columns is silently ignored for them, Line_of_Credit_Requested__c still imports.
        Account target = new Account(Country__c = 'IN', Name = 'Retired Credit Columns Co');
        insert target;

        Map<String, String> fields = new Map<String, String>{
            'Credit_Line_Required__c' => 'true',
            'Credit_Line_Recommended__c' => '111',
            'Credit_Line_Consumed__c' => '222',
            'Credit_Line_Available__c' => '333',
            'Credit_Line_Actual__c' => '444',
            'Line_of_Credit_Requested__c' => '2500.75'
        };

        Test.startTest();
        AccountImportExportController.AccountUpdateResult result =
            AccountImportExportController.updateAccountFromCsv(target.Id, JSON.serialize(buildRow(fields)));
        Test.stopTest();

        System.assertEquals(true, result.success, '' + result.errorMessage);
        System.assertEquals(1, result.updatedFieldCount, 'Only Line_of_Credit_Requested__c is applied');
        Id targetId = target.Id;
        Account saved = (Account) Database.query('SELECT Line_of_Credit_Requested__c, Credit_Line_Required__c, Credit_Line_Recommended__c, '
            + 'Credit_Line_Consumed__c, Credit_Line_Available__c, Credit_Line_Actual__c FROM Account WHERE Id = :targetId');
        System.assertEquals(2500.75, saved.Line_of_Credit_Requested__c);
        System.assertEquals(false, saved.get('Credit_Line_Required__c'), 'Retired checkbox is not imported');
        System.assertEquals(null, saved.get('Credit_Line_Recommended__c'), 'Retired amount is not imported');
        System.assertEquals(null, saved.get('Credit_Line_Consumed__c'), 'Retired amount is not imported');
        System.assertEquals(null, saved.get('Credit_Line_Available__c'), 'Retired amount is not imported');
        System.assertEquals(null, saved.get('Credit_Line_Actual__c'), 'Retired amount is not imported');
    }

    @isTest
    static void testOnlyRetiredCreditColumnsReturnsError() { // AC8
        Account target = new Account(Country__c = 'IN', Name = 'Only Retired Columns Co');
        insert target;

        Test.startTest();
        AccountImportExportController.AccountUpdateResult result = AccountImportExportController.updateAccountFromCsv(
            target.Id, JSON.serialize(buildRow(new Map<String, String>{ 'Credit_Line_Actual__c' => '444', 'Credit_Line_Required__c' => 'true' })));
        Test.stopTest();

        System.assertEquals(false, result.success, 'A row with only retired columns has no recognised field');
    }

    @isTest
    static void testExportDropsRetiredCreditFieldsAndKeepsLineOfCreditRequested() { // AC8
        Account acc = new Account(Country__c = 'IN', Name = 'Export Credit Co', Line_of_Credit_Requested__c = 1200);
        insert acc;

        Test.startTest();
        AccountImportExportController.AccountExportResult exported = AccountImportExportController.exportAccountDetail(acc.Id);
        Test.stopTest();

        System.assertNotEquals(null, findField(exported.fields, 'Line_of_Credit_Requested__c'), 'Line of Credit Requested stays in the export');
        for (String retired : new List<String>{ 'Credit_Line_Required__c', 'Credit_Line_Recommended__c', 'Credit_Line_Consumed__c',
                                                'Credit_Line_Available__c', 'Credit_Line_Actual__c' }) {
            System.assertEquals(null, findField(exported.fields, retired), retired + ' is no longer exported');
        }
    }

    @isTest
    static void testExportAccountDetailInvalidId() {
        Account acc = new Account(Country__c = 'IN', Name = 'Temp Co');
        insert acc;
        Id accountId = acc.Id;
        delete acc;

        Test.startTest();
        Boolean threw = false;
        try {
            AccountImportExportController.exportAccountDetail(accountId);
        } catch (AuraHandledException e) {
            threw = true;
        }
        Test.stopTest();

        System.assertEquals(true, threw);
    }
}