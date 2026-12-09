@IsTest
private class OpportunityToOrderHandlerTest {

    /**
     * Account.Country__c is a required restricted picklist, the Opportunity lookup filter needs a
     * Branch account with the Sold To/Bill To/Ship To grouping, and inserting a Product2
     * auto-creates its standard price book entries (same setup as PgpPriceQuotationControllerTest).
     */
    @TestSetup
    static void setup() {
        String country;
        for (Schema.PicklistEntry e : Account.Country__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                country = e.getValue();
                break;
            }
        }
        String grouping;
        for (Schema.PicklistEntry e : Account.Partner_Function_Grouping__c.getDescribe().getPicklistValues()) {
            if (e.getLabel() == 'Branch - Sold To/Bill To/Ship To') {
                grouping = e.getValue();
            }
        }
        Account acct = new Account(
            Name = 'Order Handler Test Account',
            Country__c = country,
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId(),
            Partner_Function_Grouping__c = grouping
        );
        insert acct;

        // Order__c.Sales_Org__c is required, so use a sales org valid on both objects
        Set<String> orderSalesOrgs = new Set<String>();
        for (Schema.PicklistEntry e : Order__c.Sales_Org__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                orderSalesOrgs.add(e.getValue());
            }
        }
        String salesOrg;
        for (Schema.PicklistEntry e : Opportunity.Sales_Org__c.getDescribe().getPicklistValues()) {
            if (e.isActive() && orderSalesOrgs.contains(e.getValue())) {
                salesOrg = e.getValue();
                break;
            }
        }
        Opportunity opp = new Opportunity(
            Name = 'Order Handler Test Opportunity',
            AccountId = acct.Id,
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30),
            Purchase_Order_Type__c = 'Standard Order',
            Sales_Org__c = salesOrg
        );
        insert opp;

        Id stdPricebookId = Test.getStandardPricebookId();
        update new Pricebook2(Id = stdPricebookId, IsActive = true);

        Quote q = new Quote(Name = 'Order Handler Test Quote', OpportunityId = opp.Id, Pricebook2Id = stdPricebookId);
        insert q;
        String currencyCode = (String) Database.query('SELECT CurrencyIsoCode FROM Quote WHERE Id = \'' + q.Id + '\'')[0].get('CurrencyIsoCode');

        List<Product2> prods = new List<Product2>{
            new Product2(Name = 'Order Handler Product A', ProductCode = 'OHTA', IsActive = true),
            new Product2(Name = 'Order Handler Product B', ProductCode = 'OHTB', IsActive = true)
        };
        insert prods;
        Map<Id, Id> pbeByProduct = new Map<Id, Id>();
        for (PricebookEntry pbe : [
            SELECT Id, Product2Id FROM PricebookEntry
            WHERE Product2Id IN :prods AND Pricebook2Id = :stdPricebookId AND CurrencyIsoCode = :currencyCode
        ]) {
            pbeByProduct.put(pbe.Product2Id, pbe.Id);
        }

        // Product A: primary line plus a smaller non-primary line (primary wins);
        // Product B: two non-primary lines (lowest quantity wins).
        insert new List<QuoteLineItem>{
            new QuoteLineItem(QuoteId = q.Id, PricebookEntryId = pbeByProduct.get(prods[0].Id), Quantity = 500, UnitPrice = 10, Is_Primary__c = true),
            new QuoteLineItem(QuoteId = q.Id, PricebookEntryId = pbeByProduct.get(prods[0].Id), Quantity = 100, UnitPrice = 10),
            new QuoteLineItem(QuoteId = q.Id, PricebookEntryId = pbeByProduct.get(prods[1].Id), Quantity = 300, UnitPrice = 10),
            new QuoteLineItem(QuoteId = q.Id, PricebookEntryId = pbeByProduct.get(prods[1].Id), Quantity = 200, UnitPrice = 10)
        };

        update new Opportunity(Id = opp.Id, SyncedQuoteId = q.Id);
    }

    @IsTest
    static void createsOrderWhenStageMovesToClosedWon() {
        Opportunity oldOpp = [SELECT Id, StageName FROM Opportunity LIMIT 1];
        Opportunity newOpp = oldOpp.clone(true, true, false, false);
        newOpp.StageName = 'Closed Won';

        Test.startTest();
        OpportunityToOrderHandler.afterUpdate(new List<Opportunity>{ newOpp }, new List<Opportunity>{ oldOpp });
        Test.stopTest();

        List<Order__c> orders = [SELECT Id, Status__c FROM Order__c WHERE Opportunity__c = :oldOpp.Id];
        Assert.areEqual(1, orders.size(), 'One order should be created for the Closed Won opportunity');
        Assert.areEqual('Open', orders[0].Status__c, 'New order should be Open');
    }

    @IsTest
    static void ignoresOpportunityAlreadyClosedWon() {
        Opportunity oldOpp = [SELECT Id, StageName FROM Opportunity LIMIT 1];
        oldOpp.StageName = 'Closed Won';
        Opportunity newOpp = oldOpp.clone(true, true, false, false);

        Test.startTest();
        OpportunityToOrderHandler.afterUpdate(new List<Opportunity>{ newOpp }, new List<Opportunity>{ oldOpp });
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Order__c WHERE Opportunity__c = :oldOpp.Id], 'No order when stage did not change');
    }
}