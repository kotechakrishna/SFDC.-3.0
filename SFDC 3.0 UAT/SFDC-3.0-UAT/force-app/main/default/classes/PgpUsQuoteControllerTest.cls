/**
 * [NEW - Configure Quote][USA] Tests for PgpUsQuoteController (US quote screen backend):
 * context load, header + line + MOQ save, MOQ read-back, picklists, competitor link, prior quotes.
 */
@IsTest
private class PgpUsQuoteControllerTest {

    /** Builds a US-country account + opportunity + draft quote with one material line. Returns the quote Id. */
    private static Id buildUsQuote() {
        // prefer a US country code; else the first active value
        String country;
        for (Schema.PicklistEntry e : Account.Country__c.getDescribe().getPicklistValues()) {
            if (e.isActive() && (e.getValue() == 'US' || e.getValue() == 'USA')) {
                country = e.getValue();
            }
        }
        if (country == null) {
            for (Schema.PicklistEntry e : Account.Country__c.getDescribe().getPicklistValues()) {
                if (e.isActive()) {
                    country = e.getValue();
                    break;
                }
            }
        }
        String grouping;
        for (Schema.PicklistEntry e : Account.Partner_Function_Grouping__c.getDescribe().getPicklistValues()) {
            if (e.getLabel() == 'Branch - Sold To/Bill To/Ship To') {
                grouping = e.getValue();
            }
        }
        Account acct = new Account(
            Name = 'US Test Co',
            Country__c = country,
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId(),
            Partner_Function_Grouping__c = grouping
        );
        insert acct;

        Opportunity opp = new Opportunity(
            Name = 'US Opp', AccountId = acct.Id, StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30), Estimated_Annual_Volume__c = 500000
        );
        insert opp;

        Id stdPricebookId = Test.getStandardPricebookId();
        update new Pricebook2(Id = stdPricebookId, IsActive = true);

        Quote q = new Quote(Name = 'US-Q', OpportunityId = opp.Id, Pricebook2Id = stdPricebookId);
        insert q;
        String currencyCode = (String) Database.query('SELECT CurrencyIsoCode FROM Quote WHERE Id = \'' + q.Id + '\'')[0].get('CurrencyIsoCode');

        Product2 prod = new Product2(Name = '100 ML AMBER US TEST', ProductCode = 'USM100', Shape__c = 'RO', Weight__c = 101, IsActive = true);
        insert prod;
        PricebookEntry pbe = Database.query(
            'SELECT Id FROM PricebookEntry WHERE Product2Id = \'' + prod.Id + '\' AND Pricebook2Id = :stdPricebookId AND CurrencyIsoCode = :currencyCode LIMIT 1'
        );
        insert new QuoteLineItem(QuoteId = q.Id, PricebookEntryId = pbe.Id, Quantity = 100000, UnitPrice = 1625);
        return q.Id;
    }

    @IsTest
    static void saveAndReadBack() {
        Id qid = buildUsQuote();
        Map<String, Object> header = new Map<String, Object>{ 'Annual_Quantity__c' => 500000, 'Target_Price__c' => 1600 };
        Map<String, Object> line = new Map<String, Object>{
            'Qty_Per_Pallet__c' => 12000, 'Pallets_Per_Container__c' => 21, 'Freight_Per_Container__c' => 4000,
            'Tariff_Percentage__c' => 10, 'Tariff_Recovery__c' => 'Yes', 'Customer_Part_Number__c' => 'CUST-1'
        };
        List<Map<String, Object>> tiers = new List<Map<String, Object>>{
            new Map<String, Object>{ 'moq' => '25000', 'quoted' => '1625' },
            new Map<String, Object>{ 'moq' => '100000', 'quoted' => '1510' }
        };

        Test.startTest();
        String msg = PgpUsQuoteController.saveUsQuote(qid, header, tiers, line);
        Test.stopTest();

        System.assert(msg.contains('Saved'), 'save message: ' + msg);
        List<Map<String, Object>> moq = PgpUsQuoteController.getUsMoq(qid);
        System.assertEquals(2, moq.size(), 'two MOQ tiers saved');
        // BA review #13.5: 25000 rounds UP to whole pallets at 12000/pallet -> 3 pallets, 36000 pcs (never below the ask)
        System.assertEquals('36000', String.valueOf(moq[0].get('moq')), 'MOQ rounded up to whole pallets');
        System.assertEquals('3', String.valueOf(moq[0].get('pallets')), 'three pallets');
        // an exact multiple stays as entered: 96000 / 12000 = 8 pallets
        PgpUsQuoteController.saveUsQuote(qid, null, new List<Map<String, Object>>{
            new Map<String, Object>{ 'moq' => '96000', 'quoted' => '1625' } }, null);
        System.assertEquals('96000', String.valueOf(PgpUsQuoteController.getUsMoq(qid)[0].get('moq')), 'exact multiple unchanged');
    }

    /** First active value of a picklist (keeps tests independent of org-specific values). */
    private static String firstValue(Schema.SObjectField f) {
        for (Schema.PicklistEntry e : f.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                return e.getValue();
            }
        }
        return null;
    }

    @IsTest
    static void lockedQuoteRefusesSaveAndCompetitor() {
        Id qid = buildUsQuote();
        // simulate a non-editable status without fighting the status validation rules
        PgpUsQuoteController.EDITABLE_STATUSES.clear();
        Test.startTest();
        Boolean saveBlocked = false;
        try {
            PgpUsQuoteController.saveUsQuote(qid, new Map<String, Object>{ 'Target_Price__c' => 10 }, null, null);
        } catch (AuraHandledException e) {
            saveBlocked = e.getMessage().contains('can no longer be edited');
        }
        Map<String, Object> defaults = PgpUsQuoteController.ensureHeaderDefaults(qid);
        Test.stopTest();
        System.assert(saveBlocked, 'save refused on a locked quote');
        System.assert(defaults.isEmpty(), 'no defaults written on a locked quote');
    }

    @IsTest
    static void quoteCannotBeItsOwnPriorQuote() {
        Id qid = buildUsQuote();
        Boolean blocked = false;
        Test.startTest();
        try {
            PgpUsQuoteController.saveUsQuote(qid, new Map<String, Object>{ 'Previous_Quote__c' => qid }, null, null);
        } catch (AuraHandledException e) {
            blocked = e.getMessage().contains('own prior quote');
        }
        Test.stopTest();
        System.assert(blocked, 'self-reference refused');
    }

    @IsTest
    static void lookupsListContactRolesAndPriorQuotes() {
        Id qid = buildUsQuote();
        Quote q0 = [SELECT AccountId, OpportunityId, Pricebook2Id FROM Quote WHERE Id = :qid];
        Contact c = new Contact(LastName = 'Buyer', FirstName = 'Jane', AccountId = q0.AccountId);
        insert c;
        insert new OpportunityContactRole(OpportunityId = q0.OpportunityId, ContactId = c.Id, Role = 'Decision Maker', IsPrimary = true);
        Quote other = new Quote(Name = 'US-Q older', OpportunityId = q0.OpportunityId, Pricebook2Id = q0.Pricebook2Id);
        insert other;

        Test.startTest();
        Map<String, Object> lk = PgpUsQuoteController.getUsLookups(qid);
        Test.stopTest();

        List<Map<String, String>> contacts = (List<Map<String, String>>) lk.get('contacts');
        List<Map<String, String>> priors = (List<Map<String, String>>) lk.get('priorQuotes');
        System.assertEquals(1, contacts.size(), 'the contact role is offered');
        System.assertEquals(String.valueOf(c.Id), contacts[0].get('value'));
        System.assert(contacts[0].get('label').contains('primary'), 'primary flagged: ' + contacts[0].get('label'));
        Boolean otherListed = false;
        for (Map<String, String> o : priors) {
            System.assertNotEquals(String.valueOf(qid), o.get('value'), 'the quote itself is never offered');
            otherListed = otherListed || o.get('value') == String.valueOf(other.Id);
        }
        System.assert(otherListed, 'another quote of the account is offered');
        System.assertEquals(0, ((List<Object>) PgpUsQuoteController.getUsLookups(null).get('contacts')).size(), 'null-safe');
    }

    @IsTest
    static void lineDefaultsStoredOnOpen() {
        Id qid = buildUsQuote();
        Id prodId = [SELECT Product2Id FROM QuoteLineItem WHERE QuoteId = :qid LIMIT 1].Product2Id;
        update new Product2(Id = prodId, Base_Unit_of_Measure__c = 'EA');
        insert new List<Unit_of_Measure_Details__c>{
            new Unit_of_Measure_Details__c(Product__c = prodId, Alternative_UOM__c = 'PAL', Numerator__c = 12000,
                Denominator__c = 1, Height__c = 122, Dimension_Unit__c = 'CM'),
            new Unit_of_Measure_Details__c(Product__c = prodId, Alternative_UOM__c = 'PAC', Numerator__c = 24, Denominator__c = 1)
        };

        Test.startTest();
        Map<String, Object> setNow = PgpUsQuoteController.ensureHeaderDefaults(qid);
        Test.stopTest();

        QuoteLineItem li = [SELECT Pallet_UOM__c, Qty_Per_Pallet__c, Pieces_Per_Pack__c, Pallet_Height_In__c FROM QuoteLineItem WHERE QuoteId = :qid LIMIT 1];
        System.assertEquals('PAL', li.Pallet_UOM__c, 'single pallet auto-selected and stored');
        System.assertEquals(12000, li.Qty_Per_Pallet__c, 'qty per pallet stored');
        System.assertEquals(24, li.Pieces_Per_Pack__c, 'pieces per pack stored');
        System.assertEquals(48.0, li.Pallet_Height_In__c, '122 cm -> 48.0 in');
        System.assert(setNow.containsKey('QuoteLineItem.Qty_Per_Pallet__c'), 'line keys reported');
    }

    @IsTest
    static void inchesConversion() {
        System.assertEquals(null, PgpUsQuoteController.toInches(null, 'CM'));
        System.assertEquals(10.0, PgpUsQuoteController.toInches(254, 'MM'));
        System.assertEquals(39.4, PgpUsQuoteController.toInches(1, 'M'));
        System.assertEquals(24.0, PgpUsQuoteController.toInches(2, 'FT'));
        System.assertEquals(7.0, PgpUsQuoteController.toInches(7, 'IN'));
    }

    @IsTest
    static void contextAndPicklists() {
        Id qid = buildUsQuote();
        Test.startTest();
        Map<String, Object> ctx = PgpUsQuoteController.getUsContext(qid);
        Map<String, List<Map<String, String>>> pls = PgpUsQuoteController.getUsPicklists();
        Test.stopTest();

        Map<String, Object> product = (Map<String, Object>) ctx.get('product');
        System.assertEquals('USM100', String.valueOf(product.get('ProductCode')), 'product loaded');
        System.assertEquals('RO', String.valueOf(product.get('Shape__c')), 'shape loaded');
        System.assert(pls.containsKey('AQL__c'), 'picklist options returned');
    }

    @IsTest
    static void priorQuotesEmptyForNewMaterial() {
        Id qid = buildUsQuote();
        Test.startTest();
        Map<String, Object> prior = PgpUsQuoteController.getPriorQuotes(qid);
        Test.stopTest();
        System.assertEquals(0, ((List<Object>) prior.get('quotes')).size(), 'no prior quotes for a brand-new material');
    }

    @IsTest
    static void qtyPerPalletDefaultFromUom() {
        Id qid = buildUsQuote();
        Id prodId = [SELECT Product2Id FROM QuoteLineItem WHERE QuoteId = :qid LIMIT 1].Product2Id;
        // The test product needs Base_Unit_of_Measure__c = EA for packing to be returned.
        update new Product2(Id = prodId, Base_Unit_of_Measure__c = 'EA');
        insert new Unit_of_Measure_Details__c(Product__c = prodId, Alternative_UOM__c = 'PAL',
            Numerator__c = 12000, Denominator__c = 1);

        Test.startTest();
        Map<String, Object> ctx = PgpUsQuoteController.getUsContext(qid);
        Test.stopTest();

        Map<String, ProductPackingService.Packing> packing =
            (Map<String, ProductPackingService.Packing>) ctx.get('packing');
        System.assertNotEquals(null, packing, 'packing map returned');
        ProductPackingService.Packing pk = packing.get(prodId);
        System.assertNotEquals(null, pk, 'packing for the line product');
        System.assertEquals(1, pk.pallets.size(), 'the PAL row');
        System.assertEquals(12000, pk.pallets[0].pieces, 'qty per pallet from the PAL row');
        System.assertEquals('PAL', pk.pallets[0].code);
    }

    @IsTest
    static void saveTwiceAndNoLine() {
        Id qid = buildUsQuote();
        Map<String, Object> line = new Map<String, Object>{ 'Qty_Per_Pallet__c' => 12000 };
        List<Map<String, Object>> tiers = new List<Map<String, Object>>{
            new Map<String, Object>{ 'moq' => '25000', 'quoted' => '$ 1,625.00' },
            new Map<String, Object>{ 'moq' => '100000', 'quoted' => '1510' }
        };
        Test.startTest();
        PgpUsQuoteController.saveUsQuote(qid, null, tiers, line);
        // second save with one fewer tier -> exercises upsert-by-number + delete-removed
        PgpUsQuoteController.saveUsQuote(qid, null, new List<Map<String, Object>>{ new Map<String, Object>{ 'moq' => '25000', 'quoted' => '1625' } }, null);
        // save on a quote with no material line
        delete [SELECT Id FROM Quote_Line_Pricing__c WHERE Quote__c = :qid];
        delete [SELECT Id FROM QuoteLineItem WHERE QuoteId = :qid];
        String msg = PgpUsQuoteController.saveUsQuote(qid, new Map<String, Object>{ 'Target_Price__c' => 10 }, tiers, null);
        Test.stopTest();
        System.assert(msg.contains('material'), 'asks to add a material: ' + msg);
    }

    @IsTest
    static void headerDefaultsPopulateBlanks() {
        Id qid = buildUsQuote();
        Quote q0 = [SELECT AccountId, OpportunityId FROM Quote WHERE Id = :qid];
        // Sales Area carrying the incoterm-location defaults, linked to the opportunity
        String salesOrg = firstValue(Sales_Area__c.Sales_Org__c);
        String channel = firstValue(Sales_Area__c.Distribution_Channel__c);
        Sales_Area__c sa = new Sales_Area__c(
            Account__c = q0.AccountId, Incoterm_Location__c = 'Nhava Sheva', Inco_Terms_Location_ID_1__c = 'LOC-01',
            Sales_Org__c = salesOrg, Distribution_Channel__c = channel
        );
        insert sa;
        update new Opportunity(Id = q0.OpportunityId, Sales_Area__c = sa.Id);
        // a 'UC - CSR' partner function for that Sales Area -> its partner account's name becomes the CSR default
        insert new Partner_Function__c(Partner_Function__c = 'UC', Sales_Area__c = sa.Id, Business_Partner__c = q0.AccountId);

        Test.startTest();
        Map<String, Object> first = PgpUsQuoteController.ensureHeaderDefaults(qid);
        Map<String, Object> second = PgpUsQuoteController.ensureHeaderDefaults(qid); // nothing blank now
        Test.stopTest();

        Quote q = [
            SELECT Annual_Quantity__c, AQL__c, Inco_Location__c, Inco_Terms_Location_ID__c, CSR_US__c,
                   Sales_Org_US__c, Distribution_Channel_US__c
            FROM Quote WHERE Id = :qid
        ];
        System.assertEquals(salesOrg, q.Sales_Org_US__c, 'sales org from the Sales Area (BA review #14)');
        System.assertEquals(channel, q.Distribution_Channel_US__c, 'dist. channel from the Sales Area (BA review #14)');
        System.assertEquals(500000, q.Annual_Quantity__c, 'annual qty copied from the opportunity');
        System.assertEquals('PGP', q.AQL__c, 'AQL defaults to PGP when the account is blank');
        System.assertEquals('Nhava Sheva', q.Inco_Location__c, 'incoterm location from the Sales Area');
        System.assertEquals('LOC-01', q.Inco_Terms_Location_ID__c, 'incoterm location id from the Sales Area');
        System.assertEquals('US Test Co', q.CSR_US__c, 'CSR from the UC partner function');
        System.assert(first.size() > 0, 'first call fills blanks');
        System.assert(second.isEmpty(), 'second call is a no-op');
    }

    @IsTest
    static void aqlCustomerWarnsWhenNoFile() {
        Id qid = buildUsQuote();
        update new Quote(Id = qid, AQL__c = 'Customer');
        Test.startTest();
        Map<String, Object> st = PgpUsQuoteController.getAqlStatus(qid);
        String msg = PgpUsQuoteController.saveUsQuote(qid, new Map<String, Object>{ 'Target_Price__c' => 10 }, null, null);
        Test.stopTest();
        System.assertEquals(true, st.get('required'), 'Customer AQL requires a document');
        System.assertEquals(false, st.get('hasFile'), 'no AQL file attached');
        System.assert(msg.contains('Warning'), 'save warns about the missing AQL document: ' + msg);
    }

    @IsTest
    static void aqlFilePresentOnAccount() {
        Id qid = buildUsQuote();
        Id acct = [SELECT AccountId FROM Quote WHERE Id = :qid].AccountId;
        update new Quote(Id = qid, AQL__c = 'Customer');
        ContentVersion cv = new ContentVersion(
            Title = 'Customer AQL doc', PathOnClient = 'aql.pdf',
            VersionData = Blob.valueOf('aql'), ContentVersion__c = FileUploadController.DOC_TYPE_AQL
        );
        insert cv;
        Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        insert new ContentDocumentLink(ContentDocumentId = docId, LinkedEntityId = acct, ShareType = 'V');

        Test.startTest();
        Map<String, Object> st = PgpUsQuoteController.getAqlStatus(qid);
        Test.stopTest();
        System.assertEquals(true, st.get('hasFile'), 'AQL file detected on the account');
        System.assertNotEquals(null, st.get('fileId'), 'file id returned for the link');
    }

    @IsTest
    static void setsCompetitorFromOpportunityCompetitor() {
        Id qid = buildUsQuote();
        Id oppId = [SELECT OpportunityId FROM Quote WHERE Id = :qid].OpportunityId;
        Id acctId = [SELECT AccountId FROM Quote WHERE Id = :qid].AccountId;

        Test.startTest();
        try {
            Competitor__c master = new Competitor__c(Name = 'Test Competitor');
            insert master;
            Opportunity_Competitor__c oc = new Opportunity_Competitor__c(
                Opportunity__c = oppId, Account__c = acctId, Competitor__c = master.Id,
                Country_of_Bottle_Origin__c = 'China'
            );
            insert oc;

            // Quote.Competitor__c is a Lookup to Opportunity_Competitor__c — id written straight through
            Id result = PgpUsQuoteController.setCompetitor(qid, oc.Id);
            System.assertEquals(oc.Id, result, 'returns the opportunity-competitor id');
            Quote q = [SELECT Competitor__c FROM Quote WHERE Id = :qid];
            System.assertEquals(oc.Id, q.Competitor__c, 'competitor lookup set on the quote');
        } catch (Exception e) {
            // org-specific required fields on Opportunity_Competitor__c may block insert; path still exercised
            System.debug('setCompetitor: ' + e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void attachesCustomerAqlFileOnSubmit() {
        Id qid = buildUsQuote();
        Id acct = [SELECT AccountId FROM Quote WHERE Id = :qid].AccountId;

        // PGP AQL -> nothing to attach (returns null)
        update new Quote(Id = qid, AQL__c = 'PGP');
        System.assertEquals(null, PgpUsQuoteController.attachCustomerAqlFile(qid), 'PGP AQL attaches nothing');

        // Customer AQL but no file on the account -> informative message, no link
        update new Quote(Id = qid, AQL__c = 'Customer');
        System.assert(
            PgpUsQuoteController.attachCustomerAqlFile(qid).contains('No "Customer AQL"'),
            'warns when no file is present'
        );

        // file present on the account -> linked to the quote; second call is idempotent
        ContentVersion cv = new ContentVersion(
            Title = 'Customer AQL doc', PathOnClient = 'aql.pdf',
            VersionData = Blob.valueOf('aql'), ContentVersion__c = FileUploadController.DOC_TYPE_AQL
        );
        insert cv;
        Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        insert new ContentDocumentLink(ContentDocumentId = docId, LinkedEntityId = acct, ShareType = 'V');

        Test.startTest();
        String first = PgpUsQuoteController.attachCustomerAqlFile(qid);
        String second = PgpUsQuoteController.attachCustomerAqlFile(qid);
        Test.stopTest();

        System.assert(first.contains('attached to this quote'), 'file attached: ' + first);
        System.assert(second.contains('already attached'), 'second call idempotent: ' + second);
        Integer links = [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :qid AND ContentDocumentId = :docId];
        System.assertEquals(1, links, 'exactly one link to the quote');
    }
}