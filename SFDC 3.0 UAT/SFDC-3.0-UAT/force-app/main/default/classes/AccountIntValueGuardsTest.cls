/**
 * AccountInt.putMapped() guards (acc-credit-fields, AC6): a blank currency / blank value for a required target is skipped,
 * an unknown or wrong-case value of a restricted picklist / currency is skipped, only the 9 Sales_Area__c customer-text
 * fields are truncated, any other over-length value still fails the call. Skips are reported in the 200 response and on
 * the IntgMsg__c response, in the order: success, unmapped, invalid, truncated.
 * Multi-select picklists exist on none of the mapped objects, so that branch of the guard has no test.
 */
@IsTest
private class AccountIntValueGuardsTest {

    static final String CODE = 'GUARD01';
    static final String OK = 'Account record updated successfully.';
    static final List<String> TEXT_KEYS = new List<String>{
        'SHIPPING_INSTRUCTIONS', 'SELECTION_FOR_SHIPPING', 'SHIPPING_MARK', 'NOTIFY_PARTY', 'MARKETING_NOTES',
        'PRODUCT_PROPOSAL_ITEMS', 'ADDITIONAL_TERMS', 'PRINTED_DOC_NOTES_EXTERNAL', 'HEADER_NOTE_1'
    };

    @TestSetup
    static void setup() {
        Account a = new Account(Name = 'Guard Test Company', AccountNumber = CODE, Country__c = 'IN');
        insert a;
        // Before_Account_Save sets the currency from the running user's country on insert: set a known value afterwards
        Account withCurrency = new Account(Id = a.Id);
        withCurrency.put('CurrencyIsoCode', 'EUR');
        update withCurrency;
    }

    // ---- helpers ----

    static Id accountId() {
        return [SELECT Id FROM Account WHERE AccountNumber = :CODE LIMIT 1].Id;
    }

    static void callUpdate(String body) {
        RestRequest req = new RestRequest();
        req.requestBody = Blob.valueOf(body);
        RestContext.request = req;
        RestContext.response = new RestResponse();
        AccountInt.updateAccountData();
    }

    static String responseText() {
        return RestContext.response.responseBody.toString();
    }

    static void mapFields(String objectName, Map<String, String> sapToField) {
        List<FieldsMapping__c> rows = new List<FieldsMapping__c>();
        for (String sapKey : sapToField.keySet()) {
            rows.add(new FieldsMapping__c(SAP_Api_Name__c = sapKey, Salesforce_API_Name__c = sapToField.get(sapKey),
                Salesforce_Object__c = objectName, isActive__c = true));
        }
        insert rows;
    }

    static void mapSalesAreaKeys() {
        mapFields('Sales_Area__c', new Map<String, String>{
            'SALES_ORG' => 'Sales_Org__c', 'DISTRIBUTION_CHANNEL' => 'Distribution_Channel__c',
            'DIVISION' => 'Division__c', 'INCOTERM_LOCATION' => 'Incoterm_Location__c'
        });
    }

    static Map<String, Object> areaRow(String org, String channel, String division, Map<String, Object> extra) {
        Map<String, Object> row = new Map<String, Object>{
            'SALES_ORG' => org, 'DISTRIBUTION_CHANNEL' => channel, 'DIVISION' => division, 'INCOTERM_LOCATION' => 'Mumbai'
        };
        row.putAll(extra);
        return row;
    }

    static String salesAreas(List<Map<String, Object>> rows) {
        return '"SALES_AREAS":' + JSON.serialize(rows);
    }

    static String oneArea(Map<String, Object> extra) {
        return salesAreas(new List<Map<String, Object>>{ areaRow('1100', '01', '00', extra) });
    }

    // Existing Sales Area 1100 / 01 / 00 with a known currency and Customer Group 1
    static Sales_Area__c existingArea(String currencyCode, String group1) {
        Sales_Area__c sa = new Sales_Area__c(Account__c = accountId(), Sales_Org__c = '1100', Distribution_Channel__c = '01',
            Division__c = '00', Customer_Group1__c = group1, Incoterm_Location__c = 'Old Port');
        sa.put('CurrencyIsoCode', currencyCode);
        insert sa;
        return sa;
    }

    static Sales_Area__c reloadArea(Id areaId) {
        return (Sales_Area__c) Database.query('SELECT Id, CurrencyIsoCode, Customer_Group1__c, Incoterm_Location__c, '
            + 'Shipping_Instructions__c FROM Sales_Area__c WHERE Id = :areaId');
    }

    static String currencyOf(Sales_Area__c sa) {
        return (String) sa.get('CurrencyIsoCode');
    }

    static String accountCurrency() {
        return (String) reloadAccount().get('CurrencyIsoCode');
    }

    static Account reloadAccount() {
        Id accId = accountId();
        return (Account) Database.query('SELECT Id, Name, CurrencyIsoCode, Sales_Group__c, Delivery_Priority__c, '
            + 'Search_Term_1__c, PAN__c FROM Account WHERE Id = :accId');
    }

    static String repeat(String ch, Integer count) {
        return ch.repeat(count);
    }

    // IntgMsg__c.Resp__c is a long text area (cannot be filtered): read the AccountInt logs and compare in Apex
    static Integer loggedResponses(String expected) {
        Integer n = 0;
        for (IntgMsg__c msg : [SELECT Resp__c FROM IntgMsg__c WHERE Name = 'AccountInt' ORDER BY CreatedDate DESC LIMIT 20]) {
            if (msg.Resp__c == expected) { n++; }
        }
        return n;
    }

    // ---- currency (Sales Area SALES_CURRENCY, Account ACCOUNT_CURRENCY) ----

    @IsTest
    static void blankSalesCurrencyIsSkippedAndCurrencyKept() { // AC6
        mapSalesAreaKeys();
        mapFields('Sales_Area__c', new Map<String, String>{ 'SALES_CURRENCY' => 'CurrencyIsoCode' });
        Sales_Area__c sa = existingArea('USD', 'DE');

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '",' + oneArea(new Map<String, Object>{
            'SALES_CURRENCY' => '', 'INCOTERM_LOCATION' => 'New Port' }) + '}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.areEqual(OK + ' Skipped unmapped fields: SALES_CURRENCY', responseText());
        Sales_Area__c after = reloadArea(sa.Id);
        Assert.areEqual('USD', currencyOf(after), 'Blank SAP currency keeps the Sales Area currency');
        Assert.areEqual('New Port', after.Incoterm_Location__c, 'The rest of the row is still saved');
    }

    @IsTest
    static void nullSalesCurrencyIsSkippedAndCurrencyKept() { // AC6
        mapSalesAreaKeys();
        mapFields('Sales_Area__c', new Map<String, String>{ 'SALES_CURRENCY' => 'CurrencyIsoCode' });
        Sales_Area__c sa = existingArea('GBP', 'DE');

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '",' + oneArea(new Map<String, Object>{ 'SALES_CURRENCY' => null }) + '}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.isTrue(responseText().contains('Skipped unmapped fields: SALES_CURRENCY'), responseText());
        Assert.areEqual('GBP', currencyOf(reloadArea(sa.Id)), 'JSON null keeps the Sales Area currency');
    }

    @IsTest
    static void blankAccountCurrencyIsSkippedAndCurrencyKept() { // AC6
        mapFields('Account', new Map<String, String>{ 'NAME_ORG1' => 'Name', 'ACCOUNT_CURRENCY' => 'CurrencyIsoCode' });
        String currencyBefore = accountCurrency();
        Assert.isNotNull(currencyBefore, 'Precondition: the Account has a currency');

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '","NAME_ORG1":"Guard Renamed","ACCOUNT_CURRENCY":""}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.areEqual(OK + ' Skipped unmapped fields: ACCOUNT_CURRENCY', responseText());
        Account after = reloadAccount();
        Assert.areEqual(currencyBefore, (String) after.get('CurrencyIsoCode'), 'Blank SAP currency keeps the Account currency');
        Assert.areEqual('Guard Renamed', after.Name, 'The other mapped fields are still saved');
    }

    @IsTest
    static void validSalesCurrencyIsWritten() { // AC6
        mapSalesAreaKeys();
        mapFields('Sales_Area__c', new Map<String, String>{ 'SALES_CURRENCY' => 'CurrencyIsoCode' });
        Sales_Area__c sa = existingArea('USD', 'DE');

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '",' + oneArea(new Map<String, Object>{ 'SALES_CURRENCY' => 'GBP' }) + '}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.areEqual(OK, responseText(), 'Nothing skipped, no suffix');
        Assert.areEqual('GBP', currencyOf(reloadArea(sa.Id)));
    }

    @IsTest
    static void validAccountCurrencyIsWritten() { // AC6
        mapFields('Account', new Map<String, String>{ 'ACCOUNT_CURRENCY' => 'CurrencyIsoCode' });

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '","ACCOUNT_CURRENCY":"USD"}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.areEqual(OK, responseText(), 'Nothing skipped, no suffix');
        Assert.areEqual('USD', (String) reloadAccount().get('CurrencyIsoCode'));
    }

    @IsTest
    static void unknownSalesCurrencyIsSkippedAndReportedAsInvalid() { // AC6
        mapSalesAreaKeys();
        mapFields('Sales_Area__c', new Map<String, String>{ 'SALES_CURRENCY' => 'CurrencyIsoCode' });
        Sales_Area__c sa = existingArea('USD', 'DE');

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '",' + oneArea(new Map<String, Object>{ 'SALES_CURRENCY' => 'ZZZ' }) + '}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.areEqual(OK + ' Skipped invalid values: SALES_CURRENCY=ZZZ', responseText());
        Assert.areEqual('USD', currencyOf(reloadArea(sa.Id)), 'Unknown currency is not written');
    }

    @IsTest
    static void unknownAccountCurrencyIsSkippedAndReportedAsInvalid() { // AC6
        mapFields('Account', new Map<String, String>{ 'ACCOUNT_CURRENCY' => 'CurrencyIsoCode' });
        String currencyBefore = accountCurrency();

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '","ACCOUNT_CURRENCY":"ZZZ"}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.areEqual(OK + ' Skipped invalid values: ACCOUNT_CURRENCY=ZZZ', responseText());
        Assert.areEqual(currencyBefore, accountCurrency(), 'Unknown currency is not written');
    }

    // ---- restricted picklists and blank values ----

    @IsTest
    static void unknownRestrictedPicklistValueIsSkippedWith200() { // AC6
        mapSalesAreaKeys();
        mapFields('Sales_Area__c', new Map<String, String>{ 'CUSTOMER_GROUP1' => 'Customer_Group1__c' });
        Sales_Area__c sa = existingArea('USD', 'DE');

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '",' + oneArea(new Map<String, Object>{
            'CUSTOMER_GROUP1' => 'NOPE', 'INCOTERM_LOCATION' => 'New Port' }) + '}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.areEqual(OK + ' Skipped invalid values: CUSTOMER_GROUP1=NOPE', responseText());
        Sales_Area__c after = reloadArea(sa.Id);
        Assert.areEqual('DE', after.Customer_Group1__c, 'Unknown value is not written, the old value stays');
        Assert.areEqual('New Port', after.Incoterm_Location__c, 'The rest of the row is still saved');
    }

    @IsTest
    static void wrongCaseRestrictedPicklistValueIsSkipped() { // AC6
        mapSalesAreaKeys();
        mapFields('Sales_Area__c', new Map<String, String>{ 'CUSTOMER_GROUP1' => 'Customer_Group1__c' });
        Sales_Area__c sa = existingArea('USD', 'DE');

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '",' + oneArea(new Map<String, Object>{ 'CUSTOMER_GROUP1' => 'ag' }) + '}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.areEqual(OK + ' Skipped invalid values: CUSTOMER_GROUP1=ag', responseText(), 'AG is valid, ag is not');
        Assert.areEqual('DE', reloadArea(sa.Id).Customer_Group1__c);
    }

    @IsTest
    static void validRestrictedPicklistValueIsWritten() { // AC6
        mapSalesAreaKeys();
        mapFields('Sales_Area__c', new Map<String, String>{ 'CUSTOMER_GROUP1' => 'Customer_Group1__c' });
        Sales_Area__c sa = existingArea('USD', 'DE');

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '",' + oneArea(new Map<String, Object>{ 'CUSTOMER_GROUP1' => 'AG' }) + '}');
        Test.stopTest();

        Assert.areEqual(OK, responseText(), 'Nothing skipped, no suffix');
        Assert.areEqual('AG', reloadArea(sa.Id).Customer_Group1__c);
    }

    @IsTest
    static void blankValueOnNillableRestrictedPicklistStillClears() { // AC6
        mapSalesAreaKeys();
        mapFields('Sales_Area__c', new Map<String, String>{ 'CUSTOMER_GROUP1' => 'Customer_Group1__c' });
        Sales_Area__c sa = existingArea('USD', 'DE');

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '",' + oneArea(new Map<String, Object>{ 'CUSTOMER_GROUP1' => '' }) + '}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.areEqual(OK, responseText(), 'A blank on a nillable field is a clear, not a skip');
        Assert.isNull(reloadArea(sa.Id).Customer_Group1__c, 'SAP blank clears the picklist');
    }

    @IsTest
    static void blankValueForRequiredAccountFieldIsSkipped() { // AC6
        mapFields('Account', new Map<String, String>{ 'NAME_ORG1' => 'Name', 'SEARCH_TERM' => 'Search_Term_1__c' });

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '","NAME_ORG1":"","SEARCH_TERM":"KEPT"}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.areEqual(OK + ' Skipped unmapped fields: NAME_ORG1', responseText());
        Account after = reloadAccount();
        Assert.areEqual('Guard Test Company', after.Name, 'Blank Name is not written');
        Assert.areEqual('KEPT', after.Search_Term_1__c, 'Other fields are still saved');
    }

    @IsTest
    static void accountRestrictedPicklistGuardAppliesToTopLevelAndExtView() { // AC6
        mapFields('Account', new Map<String, String>{
            'EXT_VIEW' => 'EXT_VEIW__c', 'ACC_SALES_GROUP' => 'Sales_Group__c', 'ACC_DELIVERY_PRIORITY' => 'Delivery_Priority__c',
            'SEARCH_TERM' => 'Search_Term_1__c' });

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '","ACC_SALES_GROUP":"s01",'
            + '"EXT_VIEW":[{"ACC_DELIVERY_PRIORITY":"7","SEARCH_TERM":"INNER"}]}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.isTrue(responseText().contains('Skipped invalid values: '), responseText());
        Assert.isTrue(responseText().contains('ACC_SALES_GROUP=s01'), 'Top-level wrong case: ' + responseText());
        Assert.isTrue(responseText().contains('ACC_DELIVERY_PRIORITY=7'), 'Inner EXT_VIEW unknown value: ' + responseText());
        Account after = reloadAccount();
        Assert.isNull(after.Sales_Group__c, 'Wrong-case value not written');
        Assert.isNull(after.Delivery_Priority__c, 'Unknown EXT_VIEW value not written');
        Assert.areEqual('INNER', after.Search_Term_1__c, 'Valid inner EXT_VIEW values are still written');
    }

    @IsTest
    static void validAccountRestrictedPicklistValueIsWritten() { // AC6
        mapFields('Account', new Map<String, String>{ 'ACC_SALES_GROUP' => 'Sales_Group__c' });

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '","ACC_SALES_GROUP":"S01"}');
        Test.stopTest();

        Assert.areEqual(OK, responseText(), 'Nothing skipped, no suffix');
        Assert.areEqual('S01', reloadAccount().Sales_Group__c);
    }

    // ---- truncation of the 9 customer-text fields ----

    @IsTest
    static void customerTextFieldsOverLengthAreTruncated() { // AC6
        mapSalesAreaKeys();
        Map<String, String> textMap = new Map<String, String>{
            'SHIPPING_INSTRUCTIONS' => 'Shipping_Instructions__c', 'SELECTION_FOR_SHIPPING' => 'Selection_for_Shipping__c',
            'SHIPPING_MARK' => 'Shipping_Mark__c', 'NOTIFY_PARTY' => 'Notify_Party__c', 'MARKETING_NOTES' => 'Marketing_Notes__c',
            'PRODUCT_PROPOSAL_ITEMS' => 'Product_Proposal_Items__c', 'ADDITIONAL_TERMS' => 'Additional_Terms__c',
            'PRINTED_DOC_NOTES_EXTERNAL' => 'Printed_Doc_Notes_External__c', 'HEADER_NOTE_1' => 'Header_Note_1__c'
        };
        mapFields('Sales_Area__c', textMap);
        Map<String, Object> extra = new Map<String, Object>();
        for (String key : TEXT_KEYS) { extra.put(key, repeat('A', 300)); }

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '",' + oneArea(extra) + '}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.isTrue(responseText().contains(' Truncated: '), responseText());
        for (String key : TEXT_KEYS) {
            Assert.isTrue(responseText().contains(key), key + ' is reported as truncated: ' + responseText());
        }
        Id accId = accountId();
        Sales_Area__c sa = (Sales_Area__c) Database.query('SELECT Shipping_Instructions__c, Selection_for_Shipping__c, Shipping_Mark__c, '
            + 'Notify_Party__c, Marketing_Notes__c, Product_Proposal_Items__c, Additional_Terms__c, Printed_Doc_Notes_External__c, '
            + 'Header_Note_1__c FROM Sales_Area__c WHERE Account__c = :accId');
        for (String key : TEXT_KEYS) {
            String value = (String) sa.get(textMap.get(key));
            Assert.areEqual(255, value.length(), textMap.get(key) + ' is cut to the field length');
            Assert.areEqual(repeat('A', 255), value, textMap.get(key) + ' keeps the first 255 characters');
        }
    }

    @IsTest
    static void customerTextWithinLengthIsNotTruncated() { // AC6
        mapSalesAreaKeys();
        mapFields('Sales_Area__c', new Map<String, String>{ 'SHIPPING_INSTRUCTIONS' => 'Shipping_Instructions__c' });
        Sales_Area__c sa = existingArea('USD', 'DE');
        String exact = repeat('B', 255);

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '",' + oneArea(new Map<String, Object>{ 'SHIPPING_INSTRUCTIONS' => exact }) + '}');
        Test.stopTest();

        Assert.areEqual(OK, responseText(), 'A value that fits is not reported');
        Assert.areEqual(exact, reloadArea(sa.Id).Shipping_Instructions__c);
    }

    @IsTest
    static void overLengthOnAnotherSalesAreaFieldStillFailsWith500() { // AC6
        mapSalesAreaKeys();
        mapFields('Account', new Map<String, String>{ 'NAME_ORG1' => 'Name' });

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '","NAME_ORG1":"Should Roll Back",' + oneArea(new Map<String, Object>{
            'INCOTERM_LOCATION' => repeat('C', 71) }) + '}');
        Test.stopTest();

        Assert.areEqual(500, RestContext.response.statusCode, 'Incoterm_Location__c (70) is not a truncatable field: ' + responseText());
        Assert.isTrue(responseText().contains('Incoterm_Location__c'), responseText());
        Assert.areEqual('Guard Test Company', reloadAccount().Name, 'The Account update is rolled back');
        Assert.areEqual(0, [SELECT COUNT() FROM Sales_Area__c WHERE Account__c = :accountId()]);
    }

    @IsTest
    static void overLengthIdentifierPanStillFailsWith500() { // AC6
        mapFields('Account', new Map<String, String>{ 'NAME_ORG1' => 'Name', 'PAN' => 'PAN__c' });

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '","NAME_ORG1":"Should Roll Back","PAN":"' + repeat('9', 14) + '"}');
        Test.stopTest();

        Assert.areEqual(500, RestContext.response.statusCode, 'PAN__c (10) is never truncated: ' + responseText());
        Assert.isTrue(responseText().contains('PAN__c'), responseText());
        Account after = reloadAccount();
        Assert.areEqual('Guard Test Company', after.Name, 'The Account update is rolled back');
        Assert.isNull(after.PAN__c);
    }

    // ---- child-row guards (Company_Code_Detail__c, Credit_Management_Detail__c) ----

    @IsTest
    static void companyCodeRowUnknownPicklistSkippedAndRowSaved() { // AC6
        mapFields('Company_Code_Detail__c', new Map<String, String>{
            'COMPANY_CODE' => 'Company_Code__c', 'SORT_KEY' => 'Sort_Key__c', 'CC_PAYMENT_TERMS' => 'Payment_Terms__c' });

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '","COMPANY_CODES":[{"COMPANY_CODE":"1100","SORT_KEY":"001","CC_PAYMENT_TERMS":"ZZZZ"}]}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.areEqual(OK + ' Skipped invalid values: CC_PAYMENT_TERMS=ZZZZ', responseText());
        Company_Code_Detail__c cc = [SELECT Company_Code__c, Sort_Key__c, Payment_Terms__c FROM Company_Code_Detail__c
                                     WHERE Account__c = :accountId()];
        Assert.areEqual('1100', cc.Company_Code__c);
        Assert.areEqual('001', cc.Sort_Key__c, 'Valid fields of the row are saved');
        Assert.isNull(cc.Payment_Terms__c, 'Unknown payment terms is not written');
    }

    @IsTest
    static void companyCodeBlankRequiredKeyFailsTheCall() { // AC6
        mapFields('Company_Code_Detail__c', new Map<String, String>{ 'COMPANY_CODE' => 'Company_Code__c', 'SORT_KEY' => 'Sort_Key__c' });
        mapFields('Account', new Map<String, String>{ 'NAME_ORG1' => 'Name' });

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '","NAME_ORG1":"Should Roll Back","COMPANY_CODES":[{"COMPANY_CODE":"","SORT_KEY":"001"}]}');
        Test.stopTest();

        Assert.areEqual(500, RestContext.response.statusCode, responseText());
        Assert.isTrue(responseText().contains('Company_Code__c required in every row'), responseText());
        Assert.areEqual('Guard Test Company', reloadAccount().Name, 'The Account update is rolled back');
        Assert.areEqual(0, [SELECT COUNT() FROM Company_Code_Detail__c WHERE Account__c = :accountId()]);
    }

    @IsTest
    static void creditInfoRowGuardsApply() { // AC6
        mapFields('Credit_Management_Detail__c', new Map<String, String>{
            'CREDIT_SEGMENT' => 'Credit_Segment__c', 'RISK_CLASS' => 'Risk_Class__c', 'SCORE' => 'Score__c' });

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '","CREDIT_INFOS":[{"CREDIT_SEGMENT":"0001","RISK_CLASS":"Z","SCORE":"  42"}]}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.areEqual(OK + ' Skipped invalid values: RISK_CLASS=Z', responseText());
        Credit_Management_Detail__c cr = [SELECT Credit_Segment__c, Risk_Class__c, Score__c FROM Credit_Management_Detail__c
                                          WHERE Account__c = :accountId()];
        Assert.areEqual('0001', cr.Credit_Segment__c);
        Assert.isNull(cr.Risk_Class__c, 'Unknown risk class is not written');
        Assert.areEqual('42', cr.Score__c, 'Valid fields of the row are saved (trimmed)');
    }

    @IsTest
    static void creditInfoUnknownKeyValueFailsTheCall() { // AC6
        mapFields('Credit_Management_Detail__c', new Map<String, String>{ 'CREDIT_SEGMENT' => 'Credit_Segment__c' });

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '","CREDIT_INFOS":[{"CREDIT_SEGMENT":"NOPE"}]}');
        Test.stopTest();

        Assert.areEqual(500, RestContext.response.statusCode, 'An unknown key value leaves the row without its key: ' + responseText());
        Assert.isTrue(responseText().contains('Credit_Segment__c required in every row'), responseText());
        Assert.areEqual(0, [SELECT COUNT() FROM Credit_Management_Detail__c WHERE Account__c = :accountId()]);
    }

    // ---- response order and IntgMsg ----

    @IsTest
    static void responseListsUnmappedThenInvalidThenTruncatedAndIsLogged() { // AC6
        mapSalesAreaKeys();
        mapFields('Account', new Map<String, String>{ 'GONE_KEY' => 'Nonexistent__c', 'ACC_SALES_GROUP' => 'Sales_Group__c' });
        mapFields('Sales_Area__c', new Map<String, String>{ 'SHIPPING_INSTRUCTIONS' => 'Shipping_Instructions__c' });
        String expected = OK + ' Skipped unmapped fields: GONE_KEY Skipped invalid values: ACC_SALES_GROUP=ZZZ Truncated: SHIPPING_INSTRUCTIONS';

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '","GONE_KEY":"x","ACC_SALES_GROUP":"ZZZ",'
            + oneArea(new Map<String, Object>{ 'SHIPPING_INSTRUCTIONS' => repeat('D', 400) }) + '}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.areEqual(expected, responseText(), 'Order: success, unmapped, invalid, truncated');
        Assert.areEqual(1, loggedResponses(expected), 'The same text is stored on the IntgMsg__c response');
    }

    @IsTest
    static void cleanCallHasNoSuffix() { // AC6
        mapFields('Account', new Map<String, String>{ 'NAME_ORG1' => 'Name' });

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '","NAME_ORG1":"Plain Rename"}');
        Test.stopTest();

        Assert.areEqual(OK, responseText());
        Assert.areEqual(1, loggedResponses(OK));
    }

    // ---- bulk: 160 distinct Sales Org x Channel x Division rows mixing valid and invalid values ----
    // 160 = every distinct combination (5 x 4 x 8) one Account can hold; the business key rejects duplicates,
    // so 251 distinct rows are impossible on a single Account.
    @IsTest
    static void bulkSalesAreaRowsMixingValidAndInvalidValues() { // AC6
        mapSalesAreaKeys();
        mapFields('Sales_Area__c', new Map<String, String>{
            'SALES_CURRENCY' => 'CurrencyIsoCode', 'CUSTOMER_GROUP1' => 'Customer_Group1__c',
            'SHIPPING_INSTRUCTIONS' => 'Shipping_Instructions__c' });
        List<String> orgs = new List<String>{ '1100', '2100', '4100', '5100', '9100' };
        List<String> channels = new List<String>{ '01', '02', '03', '04' };
        List<String> divisions = new List<String>{ '00', 'CP', 'FB', 'GE', 'LS', 'PH', 'RP', 'SP' };
        List<Map<String, Object>> rows = new List<Map<String, Object>>();
        Integer i = 0;
        for (String o : orgs) {
            for (String c : channels) {
                for (String d : divisions) {
                    rows.add(areaRow(o, c, d, new Map<String, Object>{
                        'SALES_CURRENCY' => Math.mod(i, 5) == 0 ? '' : 'USD',
                        'CUSTOMER_GROUP1' => Math.mod(i, 2) == 0 ? 'ACM' : 'BAD',
                        'SHIPPING_INSTRUCTIONS' => repeat('E', Math.mod(i, 3) == 0 ? 300 : 20) }));
                    i++;
                }
            }
        }

        Test.startTest();
        callUpdate('{"CUSTOMER_CODE":"' + CODE + '",' + salesAreas(rows) + '}');
        Test.stopTest();

        Assert.areEqual(200, RestContext.response.statusCode, responseText());
        Assert.areEqual(OK + ' Skipped unmapped fields: SALES_CURRENCY Skipped invalid values: CUSTOMER_GROUP1=BAD'
            + ' Truncated: SHIPPING_INSTRUCTIONS', responseText(), 'Each key is reported once, not once per row');
        Id accId = accountId();
        List<Sales_Area__c> areas = (List<Sales_Area__c>) Database.query('SELECT CurrencyIsoCode, Customer_Group1__c, Shipping_Instructions__c '
            + 'FROM Sales_Area__c WHERE Account__c = :accId');
        Assert.areEqual(160, areas.size(), 'Every row is saved');
        Integer usd = 0;
        Integer acm = 0;
        Integer cut = 0;
        Integer fit = 0;
        for (Sales_Area__c sa : areas) {
            if ((String) sa.get('CurrencyIsoCode') == 'USD') { usd++; }
            if (sa.Customer_Group1__c == 'ACM') { acm++; }
            if (sa.Shipping_Instructions__c.length() == 255) { cut++; }
            if (sa.Shipping_Instructions__c.length() == 20) { fit++; }
        }
        // 32 rows (index mod 5 = 0) have a blank currency and keep the default currency
        Assert.areEqual(UserInfo.getDefaultCurrency() == 'USD' ? 160 : 128, usd, 'Blank-currency rows are not written as USD');
        Assert.areEqual(80, acm, 'Valid Customer Group 1 written on half the rows, the BAD ones are skipped');
        Assert.areEqual(54, cut, 'Every third row is cut to 255');
        Assert.areEqual(106, fit, 'The other rows keep their 20 characters');
    }
}