/**
 * [NEW] Tests for the restructured SAP material-pricing fetch (MaterialPricingService +
 * MaterialPricingResponseHandler). Mocks the CPI token + pricing callouts.
 */
@IsTest
private class MaterialPricingServiceTest {

    private static final String MATERIAL = 'USM100';

    /** Mock: token endpoint -> access_token; pricing endpoint -> the configured status/body. */
    private class PricingMock implements HttpCalloutMock {
        Integer status;
        String body;
        PricingMock(Integer status, String body) {
            this.status = status;
            this.body = body;
        }
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            if (req.getEndpoint().contains('SAP_Token')) {
                res.setStatusCode(200);
                res.setBody('{"access_token":"tok123"}');
                return res;
            }
            res.setStatusCode(status);
            res.setBody(body);
            return res;
        }
    }

    /** US-country account + opportunity + draft quote (Incoterm EXW) with one material line. */
    private static Id buildQuote(String incoterm) {
        String country;
        for (Schema.PicklistEntry e : Account.Country__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) { country = e.getValue(); break; }
        }
        String grouping;
        for (Schema.PicklistEntry e : Account.Partner_Function_Grouping__c.getDescribe().getPicklistValues()) {
            if (e.getLabel() == 'Branch - Sold To/Bill To/Ship To') { grouping = e.getValue(); }
        }
        Account acc = new Account(
            Name = 'MP Test Co', Country__c = country,
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId(),
            Partner_Function_Grouping__c = grouping
        );
        insert acc;
        Opportunity opp = new Opportunity(
            Name = 'MP Opp', AccountId = acc.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30)
        );
        insert opp;
        Id stdPb = Test.getStandardPricebookId();
        update new Pricebook2(Id = stdPb, IsActive = true);
        Quote q = new Quote(Name = 'MP-Q', OpportunityId = opp.Id, Pricebook2Id = stdPb, Inco_Term__c = incoterm);
        insert q;
        String cur = (String) Database.query('SELECT CurrencyIsoCode FROM Quote WHERE Id = \'' + q.Id + '\'')[0].get('CurrencyIsoCode');
        Product2 prod = new Product2(Name = 'MP Bottle', ProductCode = MATERIAL, IsActive = true);
        insert prod;
        PricebookEntry pbe = Database.query(
            'SELECT Id FROM PricebookEntry WHERE Product2Id = \'' + prod.Id + '\' AND Pricebook2Id = :stdPb AND CurrencyIsoCode = :cur LIMIT 1'
        );
        insert new QuoteLineItem(QuoteId = q.Id, PricebookEntryId = pbe.Id, Quantity = 100000, UnitPrice = 100);
        return q.Id;
    }

    @IsTest
    static void pricesMaterial() {
        Id qid = buildQuote('EXW');
        // real CPI envelope: payload under the n0:...Response key
        String body = '{"n0:ZGBSDFM_SFDC_ZBPR_MINMAXResponse":{"ES_RETURN":{"TYPE":"S","MESSAGE":"OK"},"ET_RESULT":{"item":[' +
            '{"MATERIAL":"' + MATERIAL + '","CURRENCY":"INR","STANDARD_PRICE":"120.00","ZBPR":"150.00","ZINL":"5.00"}]}}}';
        Test.setMock(HttpCalloutMock.class, new PricingMock(200, body));

        Test.startTest();
        String msg = MaterialPricingService.fetchMaterialPricing(qid);
        Test.stopTest();

        System.assert(msg.contains('1 material(s) priced'), 'message: ' + msg);
        QuoteLineItem li = [SELECT Standard_Price_1000_Pcs__c, Base_Price_PGL__c, Inland_India_Charges__c FROM QuoteLineItem WHERE QuoteId = :qid LIMIT 1];
        System.assertEquals(120.00, li.Standard_Price_1000_Pcs__c, 'STANDARD_PRICE -> Standard price');
        System.assertEquals(150.00, li.Base_Price_PGL__c, 'ZBPR -> Base price');
        System.assertEquals(5.00, li.Inland_India_Charges__c, 'ZINL -> Inland charges');
    }

    @IsTest
    static void returnsMinMaxWithoutStoring() {
        Id qid = buildQuote('FOB - Port in India or Sri Lanka'); // incoCode -> FOB
        String body = '{"n0:ZGBSDFM_SFDC_ZBPR_MINMAXResponse":{"ES_RETURN":{"TYPE":"S","MESSAGE":"ok"},"ET_RESULT":{"item":[' +
            '{"REC_TYPE":"MIN","MATERIAL":"' + MATERIAL + '","CURRENCY":"EUR","STANDARD_PRICE":"822.29","ZBPR":"45.0","ZDPC":"0.5"},' +
            '{"REC_TYPE":"MAX","MATERIAL":"' + MATERIAL + '","CURRENCY":"EUR","STANDARD_PRICE":"822.29","ZBPR":"100.0","ZDPC":"0.0"}]}}}';
        Test.setMock(HttpCalloutMock.class, new PricingMock(200, body));

        Test.startTest();
        Map<String, Object> out = MaterialPricingService.getMaterialMinMax(qid, MATERIAL);
        Test.stopTest();

        System.assertEquals(true, out.get('ok'), 'ok');
        System.assertEquals(822.29, out.get('standard'), 'standard price');
        System.assertEquals('EUR', out.get('currency'), 'currency');
        Map<String, Object> conds = (Map<String, Object>) out.get('conditions');
        Map<String, Object> zbpr = (Map<String, Object>) conds.get('ZBPR');
        System.assertEquals(45.0, zbpr.get('min'), 'ZBPR min');
        System.assertEquals(100.0, zbpr.get('max'), 'ZBPR max');
        // nothing stored on the line
        QuoteLineItem li = [SELECT Standard_Price_1000_Pcs__c, Base_Price_PGL_Quoted__c FROM QuoteLineItem WHERE QuoteId = :qid LIMIT 1];
        System.assertEquals(null, li.Standard_Price_1000_Pcs__c, 'Min/Max fetch stores nothing');
    }

    @IsTest
    static void surfacesSapWarningNoCondition() {
        Id qid = buildQuote('EXW');
        // the real "no ZBPR condition" warning: envelope + TYPE W + ET_RESULT = ""
        String body = '{"n0:ZGBSDFM_SFDC_ZBPR_MINMAXResponse":{"ES_RETURN":{"TYPE":"W",' +
            '"MESSAGE":"No ZBPR condition found for orders dated 20.11.2025 to 20.11.2026"},"ET_RESULT":""}}';
        Test.setMock(HttpCalloutMock.class, new PricingMock(200, body));

        Test.startTest();
        String msg = MaterialPricingService.fetchMaterialPricing(qid);
        Test.stopTest();

        System.assert(msg.contains('No ZBPR condition found'), 'SAP warning surfaced: ' + msg);
        QuoteLineItem li = [SELECT Standard_Price_1000_Pcs__c FROM QuoteLineItem WHERE QuoteId = :qid LIMIT 1];
        System.assertEquals(null, li.Standard_Price_1000_Pcs__c, 'no price written on error');
    }

    @IsTest
    static void guardsMissingIncoterm() {
        Id qid = buildQuote(null); // no incoterm
        Boolean thrown = false;
        Test.startTest();
        try {
            MaterialPricingService.fetchMaterialPricing(qid);
        } catch (Exception e) {
            thrown = true; // AuraHandledException masks the message in test context
        }
        Test.stopTest();
        System.assert(thrown, 'missing incoterm should throw');
    }

    @IsTest
    static void guardsTokenFailure() {
        Id qid = buildQuote('EXW');
        Test.setMock(HttpCalloutMock.class, new PricingMock(500, '{"error":"bad"}')); // token call also non-200 via branch? token branch returns 200
        // Force token failure: a mock that fails the token endpoint
        Test.setMock(HttpCalloutMock.class, new TokenFailMock());
        Boolean thrown = false;
        Test.startTest();
        try {
            MaterialPricingService.fetchMaterialPricing(qid);
        } catch (Exception e) {
            thrown = true; // AuraHandledException masks the message in test context
        }
        Test.stopTest();
        System.assert(thrown, 'token failure should throw');
    }

    private class TokenFailMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(401);
            res.setBody('{"error":"unauthorized"}');
            return res;
        }
    }
}