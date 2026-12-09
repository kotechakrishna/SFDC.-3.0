@isTest
private class AccountIntChildRecordsTest {

    @testSetup
    static void setup() {
        insert new List<Account>{
            new Account(Name = 'SAP Customer', AccountNumber = 'CUST001', Country__c = 'IN'),
            new Account(Name = 'SAP Partner', AccountNumber = 'BP001', Country__c = 'IN')
        };
        insert new List<FieldsMapping__c>{
            mapping('Account', 'NAME_ORG1', 'Name', null),
            mapping('Account', 'HOUSE_NUMBER', 'House_Number__c', null),
            mapping('Sales_Area__c', 'SALES_ORG', 'Sales_Org__c', null),
            mapping('Sales_Area__c', 'DISTRIBUTION_CHANNEL', 'Distribution_Channel__c', null),
            mapping('Sales_Area__c', 'DIVISION', 'Division__c', null),
            mapping('Sales_Area__c', 'ORDER_COMBINATION', 'Order_Combination__c', 'Boolean'),
            mapping('Sales_Area__c', 'INCOTERM_LOCATION', 'Incoterm_Location__c', null),
            mapping('Partner_Function__c', 'PARTNER_FUNCTION', 'Partner_Function__c', null),
            mapping('Company_Code_Detail__c', 'COMPANY_CODE', 'Company_Code__c', null),
            mapping('Company_Code_Detail__c', 'SORT_KEY', 'Sort_Key__c', null),
            mapping('Credit_Management_Detail__c', 'CREDIT_SEGMENT', 'Credit_Segment__c', null),
            mapping('Credit_Management_Detail__c', 'LIMIT_DEFINED', 'Limit_Defined__c', 'Decimal'),
            mapping('Credit_Management_Detail__c', 'VALID_TO', 'Valid_To__c', 'Date'),
            // Score__c is Text in the org while the mapping says Decimal: the field type must win
            mapping('Credit_Management_Detail__c', 'SCORE', 'Score__c', 'Decimal'),
            mapping('Tax_Information__c', 'TAXTYPE', 'Tax_Information_Category__c', null),
            mapping('Tax_Information__c', 'TAXNUM', 'Tax_Number_Long__c', null),
            mapping('Tax_Information__c', 'TAXSTATUS', 'Tax_Reg_Status__c', null)
        };
    }

    static FieldsMapping__c mapping(String obj, String sapKey, String sfField, String dataType) {
        return new FieldsMapping__c(Name = obj + '-' + sfField, Salesforce_Object__c = obj, SAP_Api_Name__c = sapKey,
                                    Salesforce_API_Name__c = sfField, Data_Type__c = dataType, isActive__c = true);
    }

    static void callApi(String body) {
        RestRequest req = new RestRequest();
        req.requestBody = Blob.valueOf(body);
        RestContext.request = req;
        RestContext.response = new RestResponse();
        AccountInt.updateAccountData();
    }

    static String payload(String partnerCode, String sortKey) {
        return '{"CUSTOMER_CODE":"CUST001","NAME_ORG1":"SAP Customer Updated","HOUSE_NUMBER":"12",'
            + '"SALES_AREAS":[{"SALES_ORG":"1100","DISTRIBUTION_CHANNEL":"01","DIVISION":"00","ORDER_COMBINATION":"X","INCOTERM_LOCATION":"Mumbai",'
            + '"PARTNER_FUNCTIONS":[{"PARTNER_FUNCTION":"SP","BUSINESS_PARTNER_SAP_CODE":"' + partnerCode + '"}]}],'
            + '"COMPANY_CODES":[{"COMPANY_CODE":"1100","SORT_KEY":"' + sortKey + '"}],'
            + '"CREDIT_INFOS":[{"CREDIT_SEGMENT":"0001","LIMIT_DEFINED":"50000","VALID_TO":"20271231","SCORE":"        0"}]}';
    }

    @isTest
    static void createsThenUpdatesChildRecords() {
        Test.startTest();
        callApi(payload('BP001', '001'));
        callApi(payload('BP001', '009'));
        Test.stopTest();

        System.assertEquals(200, RestContext.response.statusCode, RestContext.response.responseBody.toString());
        Account acc = [SELECT Id, Name, House_Number__c FROM Account WHERE AccountNumber = 'CUST001'];
        System.assertEquals('SAP Customer Updated', acc.Name);
        System.assertEquals('12', acc.House_Number__c);

        Sales_Area__c sa = [SELECT Id, Order_Combination__c FROM Sales_Area__c WHERE Account__c = :acc.Id];
        System.assertEquals(true, sa.Order_Combination__c);
        // 4 defaults (BP/SP/SH/PY -> own Account) from the Sales Area After Save flow + SAP's SP -> BP001, not duplicated on the 2nd call
        System.assertEquals(5, [SELECT COUNT() FROM Partner_Function__c WHERE Sales_Area__c = :sa.Id]);
        Partner_Function__c pf = [SELECT Partner_Function__c, Business_Partner__r.AccountNumber FROM Partner_Function__c
                                  WHERE Sales_Area__c = :sa.Id AND Business_Partner__c != :acc.Id];
        System.assertEquals('BP001', pf.Business_Partner__r.AccountNumber);
        System.assertEquals('SP', pf.Partner_Function__c);

        // Second call matched on Company_Code__c and updated instead of inserting
        Company_Code_Detail__c cc = [SELECT Sort_Key__c FROM Company_Code_Detail__c WHERE Account__c = :acc.Id];
        System.assertEquals('009', cc.Sort_Key__c);

        Credit_Management_Detail__c cr = [SELECT Limit_Defined__c, Valid_To__c, Score__c FROM Credit_Management_Detail__c WHERE Account__c = :acc.Id];
        System.assertEquals('0', cr.Score__c);
        System.assertEquals(50000, cr.Limit_Defined__c);
        System.assertEquals(Date.newInstance(2027, 12, 31), cr.Valid_To__c);
    }

    @isTest
    static void unknownPartnerRollsBackEverything() {
        Test.startTest();
        callApi(payload('NOPE', '001'));
        Test.stopTest();

        System.assertEquals(500, RestContext.response.statusCode);
        System.assertEquals('SAP Customer', [SELECT Name FROM Account WHERE AccountNumber = 'CUST001'].Name);
        System.assertEquals(0, [SELECT COUNT() FROM Sales_Area__c]);
        System.assertEquals(0, [SELECT COUNT() FROM Company_Code_Detail__c]);
    }

    @isTest
    static void accountFieldsExtViewAndAttachments() {
        insert new List<FieldsMapping__c>{
            mapping('Account', 'EXT_VIEW', 'EXT_VEIW__c', null),
            mapping('Account', 'SEARCH_TERM', 'Search_Term_1__c', null)
        };
        String file = EncodingUtil.base64Encode(Blob.valueOf('pdf'));
        Test.startTest();
        callApi('{"CUSTOMER_CODE":"CUST001","EXT_VIEW":[{"SEARCH_TERM":"FROM EXT"}],'
            + '"Attachments":[{"File_Name":"Doc","File_Base64":"' + file + '","File_Type":"pdf"}]}');
        Test.stopTest();

        System.assertEquals(200, RestContext.response.statusCode, RestContext.response.responseBody.toString());
        Account acc = [SELECT Id, Search_Term_1__c, EXT_VEIW__c FROM Account WHERE AccountNumber = 'CUST001'];
        System.assertEquals('FROM EXT', acc.Search_Term_1__c);
        System.assertNotEquals(null, acc.EXT_VEIW__c);
        System.assertEquals(1, [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :acc.Id]);
    }

    @isTest
    // Accout_Status__c is not asserted: Before_Account_Save sets it to Active whenever AccountNumber is populated
    static void centralBlockSetsCheckbox() {
        insert mapping('Account', 'CENTRAL_BLOCK', 'Central_Block__c', null);
        Test.startTest();
        callApi('{"CUSTOMER_CODE":"CUST001","CENTRAL_BLOCK":"X"}');
        System.assertEquals(200, RestContext.response.statusCode, RestContext.response.responseBody.toString());
        Account blocked = [SELECT Central_Block__c FROM Account WHERE AccountNumber = 'CUST001'];
        callApi('{"CUSTOMER_CODE":"CUST001","CENTRAL_BLOCK":"O"}');
        Test.stopTest();

        System.assertEquals(true, blocked.Central_Block__c);
        System.assertEquals(false, [SELECT Central_Block__c FROM Account WHERE AccountNumber = 'CUST001'].Central_Block__c);
    }

    @isTest
    // CPI XML->JSON format: {"root": {...}}, XML tag case (Central_Block), "" for empty lists, one-row list as an object
    static void cpiRootWrappedPayload() {
        insert new List<FieldsMapping__c>{
            mapping('Account', 'CENTRAL_BLOCK', 'Central_Block__c', null),
            mapping('Account', 'DPS_BLOCK', 'DPS_Block__c', null),
            mapping('Account', 'ADVANCE_AMT', 'Customer_Advance_Data__c', null)
        };
        Test.startTest();
        callApi('{"root":{"CUSTOMER_CODE":"CUST001","NAME_ORG1":"From Root","Central_Block":"X","DPS_Block":"false",'
            + '"ADVANCE_AMT":"","Attachments":"","CreditInfos":"",'
            + '"CompanyCodes":{"item":{"COMPANY_CODE":"1100","SORT_KEY":"001"}},'
            + '"SalesAreas":[{"Sales_Org":"1100","Distribution_Channel":"01","Division":"00","Incoterm_Location":"Mumbai",'
            + '"PartnerFunctions":[{"Partner_Function":"SP","Business_Partner_SAP_Code":"BP001"}]}]}}');
        Test.stopTest();

        System.assertEquals(200, RestContext.response.statusCode, RestContext.response.responseBody.toString());
        Account acc = [SELECT Id, Name, Central_Block__c, DPS_Block__c, Customer_Advance_Data__c FROM Account WHERE AccountNumber = 'CUST001'];
        System.assertEquals('From Root', acc.Name);
        System.assertEquals(true, acc.Central_Block__c);
        System.assertEquals(false, acc.DPS_Block__c);
        System.assertEquals(null, acc.Customer_Advance_Data__c);
        System.assertEquals('001', [SELECT Sort_Key__c FROM Company_Code_Detail__c WHERE Account__c = :acc.Id].Sort_Key__c);
        Sales_Area__c sa = [SELECT Id FROM Sales_Area__c WHERE Account__c = :acc.Id];
        System.assertEquals('BP001', [SELECT Business_Partner__r.AccountNumber FROM Partner_Function__c
                                      WHERE Sales_Area__c = :sa.Id AND Business_Partner__c != :acc.Id].Business_Partner__r.AccountNumber);
    }

    @isTest
    static void requestErrors() {
        Test.startTest();
        callApi('{"NAME_ORG1":"No code"}');
        System.assertEquals(400, RestContext.response.statusCode);
        callApi('{"root":{"CUSTOMER_CODE":"","NAME_ORG1":"Blank code"}}');
        System.assertEquals(400, RestContext.response.statusCode);
        callApi('{"CUSTOMER_CODE":"CUST001"}');
        System.assertEquals(400, RestContext.response.statusCode, RestContext.response.responseBody.toString());
        callApi('{"CUSTOMER_CODE":"MISSING","NAME_ORG1":"x"}');
        System.assertEquals(404, RestContext.response.statusCode);
        callApi('{"CUSTOMER_CODE":"CUST001","COMPANY_CODES":[{"SORT_KEY":"001"}]}');
        System.assertEquals(500, RestContext.response.statusCode);
        Test.stopTest();
    }

    @isTest
    static void deletesStalesTaxInformationOnSync() {
        // Step 1: Send three tax categories from SAP
        Test.startTest();
        callApi('{"CUSTOMER_CODE":"CUST001","NAME_ORG1":"SAP Customer","TAX_DETAILS":['
            + '{"TAXTYPE":"IN1","TAXNUM":"PAN12345"},'
            + '{"TAXTYPE":"IN3","TAXNUM":"GST999"},'
            + '{"TAXTYPE":"IN5","TAXNUM":"TIN888"}]}');
        System.assertEquals(200, RestContext.response.statusCode, RestContext.response.responseBody.toString());
        Id accId = [SELECT Id FROM Account WHERE AccountNumber = 'CUST001'].Id;
        System.assertEquals(3, [SELECT COUNT() FROM Tax_Information__c WHERE Account__c = :accId], 'All 3 tax rows created');

        // Step 2: SAP sends only IN1 — IN3 and IN5 should be deleted
        callApi('{"CUSTOMER_CODE":"CUST001","NAME_ORG1":"SAP Customer","TAX_DETAILS":['
            + '{"TAXTYPE":"IN1","TAXNUM":"PAN12345-updated"}]}');
        Test.stopTest();

        System.assertEquals(200, RestContext.response.statusCode, RestContext.response.responseBody.toString());
        List<Tax_Information__c> remaining = [SELECT Tax_Information_Category__c, Tax_Number_Long__c FROM Tax_Information__c WHERE Account__c = :accId];
        System.assertEquals(1, remaining.size(), 'Only IN1 should remain after SAP sent a single-row payload');
        System.assertEquals('IN1', remaining[0].Tax_Information_Category__c);
        System.assertEquals('PAN12345-updated', remaining[0].Tax_Number_Long__c);
    }

    @isTest
    static void omittedTaxDetailsDoesNotDeleteExisting() {
        // Step 1: Create tax records via SAP
        Test.startTest();
        callApi('{"CUSTOMER_CODE":"CUST001","NAME_ORG1":"SAP Customer","TAX_DETAILS":['
            + '{"TAXTYPE":"IN1","TAXNUM":"PAN12345"}]}');
        System.assertEquals(200, RestContext.response.statusCode, RestContext.response.responseBody.toString());
        Id accId = [SELECT Id FROM Account WHERE AccountNumber = 'CUST001'].Id;
        System.assertEquals(1, [SELECT COUNT() FROM Tax_Information__c WHERE Account__c = :accId]);

        // Step 2: SAP sends a payload WITHOUT TAX_DETAILS — existing records must stay
        callApi('{"CUSTOMER_CODE":"CUST001","NAME_ORG1":"SAP Customer Updated"}');
        Test.stopTest();

        System.assertEquals(200, RestContext.response.statusCode, RestContext.response.responseBody.toString());
        System.assertEquals(1, [SELECT COUNT() FROM Tax_Information__c WHERE Account__c = :accId],
            'Omitted TAX_DETAILS should not delete existing Tax Information records');
    }
}