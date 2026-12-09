@isTest
private class SAPOutputTaxServiceTest {

    // Actual format returned by CPI for http/SFDC/Output_Tax (SAP RFC XML); CTX1 appears twice (two Sales Areas)
    private static final String SAP_XML =
        '<n0:ZGBSDFM_SFDC_BP_OUTPUT_TAXResponse xmlns:n0="urn:sap-com:document:sap:rfc:functions" '
        + 'xmlns:soap-env="http://schemas.xmlsoap.org/soap/envelope/"><ET_BP_OUTPUT_TAX>'
        + '<item><CUSTOMER_CODE/><COUNTRY_CODE>CA</COUNTRY_CODE><COUNTRY_DESC>Canada</COUNTRY_DESC>'
        + '<TAX_CONDITION_TYPE>CTX1</TAX_CONDITION_TYPE><TAX_CONDITION_TYPE_DESC>GST (Canada)</TAX_CONDITION_TYPE_DESC>'
        + '<TAX_CLASSIFICATION/><TAX_CLASSIFICATION_DESC/></item>'
        + '<item><CUSTOMER_CODE/><COUNTRY_CODE>IN</COUNTRY_CODE><COUNTRY_DESC>India</COUNTRY_DESC>'
        + '<TAX_CONDITION_TYPE>ZGST</TAX_CONDITION_TYPE><TAX_CONDITION_TYPE_DESC>GST India</TAX_CONDITION_TYPE_DESC>'
        + '<TAX_CLASSIFICATION>1</TAX_CLASSIFICATION><TAX_CLASSIFICATION_DESC>Taxable</TAX_CLASSIFICATION_DESC></item>'
        + '<item><CUSTOMER_CODE/><COUNTRY_CODE>CA</COUNTRY_CODE><COUNTRY_DESC>Canada</COUNTRY_DESC>'
        + '<TAX_CONDITION_TYPE>CTX1</TAX_CONDITION_TYPE><TAX_CONDITION_TYPE_DESC>GST (Canada)</TAX_CONDITION_TYPE_DESC></item>'
        + '</ET_BP_OUTPUT_TAX></n0:ZGBSDFM_SFDC_BP_OUTPUT_TAXResponse>';

    private class SapMock implements HttpCalloutMock {
        Integer statusCode;
        String body;
        String expectedCustomerCode;
        Integer expectedSalesAreas;
        SapMock(Integer statusCode, String body, String expectedCustomerCode, Integer expectedSalesAreas) {
            this.statusCode = statusCode;
            this.body = body;
            this.expectedCustomerCode = expectedCustomerCode;
            this.expectedSalesAreas = expectedSalesAreas;
        }
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            if (req.getEndpoint().startsWith('callout:SAP_Token')) {
                res.setStatusCode(200);
                res.setBody('{"access_token":"token"}');
                return res;
            }
            Map<String, Object> sent = (Map<String, Object>) JSON.deserializeUntyped(req.getBody());
            Assert.areEqual(expectedCustomerCode, sent.get('CUSTOMER_CODE'));
            List<Object> salesAreas = (List<Object>) sent.get('SALES_AREAS');
            Assert.areEqual(expectedSalesAreas, salesAreas.size());
            if (!salesAreas.isEmpty()) {
                Map<String, Object> first = (Map<String, Object>) salesAreas[0];
                Assert.areEqual('2100', first.get('SALES_ORG'));
                Assert.areEqual('01', first.get('DISTRIBUTION_CHANNEL'));
                Assert.areEqual('00', first.get('DIVISION'));
            }
            res.setStatusCode(statusCode);
            res.setStatus(statusCode == 200 ? 'OK' : 'Error');
            res.setBody(body);
            return res;
        }
    }

    @testSetup
    static void setupData() {
        String country;
        for (Schema.PicklistEntry entry : Account.Country__c.getDescribe().getPicklistValues()) {
            if (entry.isActive()) {
                country = entry.getValue();
                break;
            }
        }
        List<Account> accounts = new List<Account>{
            new Account(Name = 'SAP Customer', AccountNumber = '123456', Country__c = country, BillingPostalCode = '403,001'),
            new Account(Name = 'New Customer', Country__c = country, BillingPostalCode = '403,001'),
            new Account(Name = 'Empty Customer', Country__c = country, BillingPostalCode = '403,001')
        };
        insert accounts;
        insert new List<Sales_Area__c>{
            new Sales_Area__c(Account__c = accounts[0].Id, Sales_Org__c = '2100', Distribution_Channel__c = '01',
                              Division__c = '00', Incoterm_Location__c = 'Mumbai'),
            new Sales_Area__c(Account__c = accounts[1].Id, Sales_Org__c = '2100', Distribution_Channel__c = '01',
                              Division__c = '00', Incoterm_Location__c = 'Mumbai')
        };
    }

    private static Id accountId(String name) {
        return [SELECT Id FROM Account WHERE Name = :name].Id;
    }

    private static SAPOutputTaxService.Row row(String country, String type, String classification) {
        SAPOutputTaxService.Row row = new SAPOutputTaxService.Row();
        row.countryCode = country;
        row.countryDesc = country == 'IT' ? 'Italy' : 'France';
        row.conditionType = type;
        row.conditionTypeDesc = 'License ' + country;
        row.classification = classification;
        row.taxDesc = classification == null ? null : classification.substringAfter(' - ');
        row.customerCode = '123456';
        return row;
    }

    @isTest
    static void fetchSendsCustomerCodeAndSalesAreas() {
        Test.setMock(HttpCalloutMock.class, new SapMock(200, SAP_XML, '123456', 1));

        Test.startTest();
        SAPOutputTaxService.Result result = SAPOutputTaxService.fetchOutputTax(accountId('SAP Customer'));
        Test.stopTest();

        Assert.areEqual(null, result.message, 'No error expected');
        Assert.isTrue(result.success);
        Assert.areEqual(2, result.rows.size(), 'Same Country + Tax Condition Type is returned once');
        Assert.areEqual('123456', result.rows[0].customerCode, 'Blank SAP customer code falls back to the Account');
        Assert.areEqual('CA', result.rows[0].countryCode);
        Assert.areEqual('CTX1', result.rows[0].conditionType);
        Assert.areEqual('GST (Canada)', result.rows[0].conditionTypeDesc);
        Assert.areEqual('1', result.rows[1].classification);
        Assert.areEqual('Taxable', result.rows[1].taxDesc);
    }

    @isTest
    static void fetchSendsBlankCustomerCodeForNewCustomer() {
        Test.setMock(HttpCalloutMock.class, new SapMock(200,
            '{"OUTPUT_TAX":[{"COUNTRY_CODE":"IN","COUNTRY_DESC":"India","TAX_CONDITION_TYPE":"ZGST"}]}', '', 1));

        Test.startTest();
        SAPOutputTaxService.Result result = SAPOutputTaxService.fetchOutputTax(accountId('New Customer'));
        Test.stopTest();

        Assert.areEqual(null, result.message, 'No error expected');
        Assert.isTrue(result.success);
        Assert.isNull(result.rows[0].customerCode, 'Customer Code stays blank for a customer not yet in SAP');
    }

    @isTest
    static void fetchNeedsCustomerCodeOrSalesArea() {
        SAPOutputTaxService.Result result = SAPOutputTaxService.fetchOutputTax(accountId('Empty Customer'));
        Assert.isFalse(result.success);
        Assert.isTrue(result.message.contains('Sales Area'), result.message);
    }

    @isTest
    static void fetchReturnsSapErrors() {
        Id accId = accountId('SAP Customer');
        Test.startTest();
        Test.setMock(HttpCalloutMock.class, new SapMock(500, '{"E_RETURN":{"TYPE":"E","MESSAGE":"Customer not extended"}}', '123456', 1));
        SAPOutputTaxService.Result jsonError = SAPOutputTaxService.fetchOutputTax(accId);
        Test.setMock(HttpCalloutMock.class, new SapMock(500,
            '<soap-env:Fault xmlns:soap-env="http://schemas.xmlsoap.org/soap/envelope/"><faultcode>Server</faultcode>'
            + '<faultstring>Customer 123456 not found</faultstring></soap-env:Fault>', '123456', 1));
        SAPOutputTaxService.Result xmlFault = SAPOutputTaxService.fetchOutputTax(accId);
        Test.setMock(HttpCalloutMock.class, new SapMock(502, 'Bad Gateway', '123456', 1));
        SAPOutputTaxService.Result textError = SAPOutputTaxService.fetchOutputTax(accId);
        Test.setMock(HttpCalloutMock.class, new SapMock(200, '{"OUTPUT_TAX":[],"MESSAGE":"No data found"}', '123456', 1));
        SAPOutputTaxService.Result noRows = SAPOutputTaxService.fetchOutputTax(accId);
        Test.stopTest();

        Assert.isTrue(jsonError.message.contains('Customer not extended'), jsonError.message);
        Assert.isTrue(xmlFault.message.contains('Customer 123456 not found'), xmlFault.message);
        Assert.isTrue(textError.message.contains('Bad Gateway'), textError.message);
        Assert.isTrue(noRows.message.contains('No data found'), noRows.message);
        Assert.isFalse(noRows.success);
    }

    @isTest
    static void parsesWrappedJsonResponse() {
        List<SAPOutputTaxService.Row> rows = SAPOutputTaxService.parseRows(
            '{"root":{"OUTPUT_TAX":{"item":[{"COUNTRY_CODE":"IN","TAX_CONDITION_TYPE":"JOCG","TAX_CLASSIFICATION":"1"},'
            + '{"aland":"IN","tatyp":"JOSG","taxkd":""}]}}}');
        Assert.areEqual(2, rows.size());
        Assert.areEqual('JOCG', rows[0].conditionType);
        Assert.areEqual('JOSG', rows[1].conditionType);
        Assert.isNull(rows[1].classification);
    }

    @isTest
    static void savesAndReloadsAccountLevelRows() {
        Id accId = accountId('SAP Customer');

        Test.startTest();
        SAPOutputTaxService.saveAccountOutputTax(accId, new List<SAPOutputTaxService.Row>{
            row('IT', 'LCIT', '1 - Check License'),
            row('FR', 'LCFR', '0 - Do Not Check License')
        });
        // Refresh: a row without Id but same Country + Tax Condition Type updates the saved record
        SAPOutputTaxService.saveAccountOutputTax(accId, new List<SAPOutputTaxService.Row>{
            row('IT', 'LCIT', '0 - Do Not Check License')
        });
        Test.stopTest();

        SAPOutputTaxService.ScreenData data = SAPOutputTaxService.getAccountOutputTax(accId);
        Assert.areEqual('123456', data.customerCode);
        Assert.isFalse(data.approvalPending);
        Assert.areEqual(2, data.rows.size(), 'No duplicate created; FR row kept');
        Output_Tax__c italy = [SELECT Account__c, Sales_Area__c, Tax_Classification_Code__c, Tax_Description__c, Country_Desc__c
                               FROM Output_Tax__c WHERE Tax_Condition_Type_Code__c = 'LCIT'];
        Assert.areEqual(accId, italy.Account__c);
        Assert.isNull(italy.Sales_Area__c, 'Output Tax is stored at Account level');
        Assert.areEqual('0 - Do Not Check License', italy.Tax_Classification_Code__c);
        Assert.areEqual('Do Not Check License', italy.Tax_Description__c);
        Assert.areEqual('Italy', italy.Country_Desc__c);
    }

    @isTest
    static void requiresTaxClassification() {
        Boolean failed = false;
        try {
            SAPOutputTaxService.saveAccountOutputTax(accountId('SAP Customer'),
                new List<SAPOutputTaxService.Row>{ row('IT', 'LCIT', null) });
        } catch (AuraHandledException e) {
            failed = true;
            Assert.isTrue(e.getMessage().contains('Tax Classification'), e.getMessage());
        }
        Assert.isTrue(failed, 'Save without Tax Classification should be rejected');
        Assert.areEqual(0, [SELECT COUNT() FROM Output_Tax__c]);
    }

    @isTest
    static void blocksSaveWhileApprovalPending() {
        Id accId = accountId('SAP Customer');
        // Blank -> Under Secondary Approval passes the status rules without starting a real approval request
        Id approver = UserInfo.getUserId();
        update new Account(Id = accId, Approval_Status__c = 'Under Secondary Approval',
                           Approver_1__c = approver, Approver_2__c = approver, Approver_3__c = approver);
        Assert.isTrue(SAPOutputTaxService.getAccountOutputTax(accId).approvalPending);

        Boolean failed = false;
        try {
            SAPOutputTaxService.saveAccountOutputTax(accId, new List<SAPOutputTaxService.Row>{ row('IT', 'LCIT', '1 - Check License') });
        } catch (AuraHandledException e) {
            failed = true;
            Assert.areEqual(SAPOutputTaxService.APPROVAL_PENDING_MESSAGE, e.getMessage());
        }
        Assert.isTrue(failed, 'Save should be blocked while the Account is pending approval');
    }

    @isTest
    static void surfacesDmlErrors() {
        Boolean failed = false;
        try {
            // Restricted picklist: a Tax Condition Type that is not set up in Salesforce
            SAPOutputTaxService.saveAccountOutputTax(accountId('SAP Customer'),
                new List<SAPOutputTaxService.Row>{ row('IT', 'XXXX', '1 - Check License') });
        } catch (AuraHandledException e) {
            failed = true;
        }
        Assert.isTrue(failed);
    }
}