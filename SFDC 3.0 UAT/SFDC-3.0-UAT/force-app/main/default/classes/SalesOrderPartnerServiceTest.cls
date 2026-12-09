@IsTest
private class SalesOrderPartnerServiceTest {

    // Sold-To with a synced Ship-To (SH) partner
    private static PartnerSyncTestData setup() {
        PartnerSyncTestData d = PartnerSyncTestData.create();
        Partner_Function__c pf = PartnerSyncTestData.partner(d.salesArea.Id, d.shipTo.Id, 'SH');
        insert pf;
        PartnerFunctionSyncService.markSynced(d.soldTo.Id, new Set<Id>{ pf.Id });
        d.refresh();
        return d;
    }

    private static Order__c order(PartnerSyncTestData d, Id soldTo, Id shipTo) {
        return new Order__c(Name = 'SO Party Test', Status__c = 'Open', Sold_to_Party__c = soldTo, Ship_to_Party__c = shipTo,
            Sales_Org__c = PartnerSyncTestData.SALES_ORG, Distribution_Channel__c = PartnerSyncTestData.CHANNEL,
            Division__c = PartnerSyncTestData.DIVISION);
    }

    @IsTest
    static void syncedPartnerIsAcceptedAndAddressCopied() {
        PartnerSyncTestData d = setup();
        Order__c o = order(d, d.soldTo.Id, d.shipTo.Id);
        o.Bill_to_Party__c = d.soldTo.Id;

        Test.startTest();
        Database.insert(o, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Order__c saved = [SELECT Ship_To_Name__c, ShippingAddress__City__s, BillingAddress__City__s FROM Order__c WHERE Id = :o.Id WITH SYSTEM_MODE];
        Assert.areEqual(d.shipTo.Name, saved.Ship_To_Name__c, 'Ship To Name from the Ship-To account');
        Assert.areEqual(d.shipTo.BillingCity, saved.ShippingAddress__City__s, 'Shipping Address from the Ship-To account');
        Assert.areEqual(d.soldTo.BillingCity, saved.BillingAddress__City__s, 'Billing Address from the Bill-To account');
    }

    @IsTest
    static void partnerOfAnotherSoldToIsRejected() {
        PartnerSyncTestData d = setup();
        // shipTo is synced, but only as a partner of soldTo, not of soldTo2
        Order__c o = order(d, d.soldTo2.Id, d.shipTo.Id);

        Test.startTest();
        Database.SaveResult result = Database.insert(o, false, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.isFalse(result.isSuccess(), 'Ship-To must be a synced partner of this Sold-To');
        Assert.isTrue(result.getErrors()[0].getMessage().contains('Ship-To must be the Sold-To'), result.getErrors()[0].getMessage());
    }

    @IsTest
    static void prospectBranchIsRejected() {
        PartnerSyncTestData d = setup();
        Order__c o = order(d, d.soldTo.Id, d.prospect.Id);

        Test.startTest();
        Database.SaveResult result = Database.insert(o, false, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.isFalse(result.isSuccess(), 'A branch that is not approved / synced cannot be selected');
    }

    @IsTest
    static void typedAddressIsRejected() {
        PartnerSyncTestData d = setup();
        Order__c o = order(d, d.soldTo.Id, d.shipTo.Id);
        Database.insert(o, AccessLevel.SYSTEM_MODE);

        Test.startTest();
        Database.SaveResult result = Database.update(new Order__c(Id = o.Id, ShippingAddress__City__s = 'Typed City'), false, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.isFalse(result.isSuccess(), 'No address may be entered directly on the Sales Order');
        Assert.isTrue(result.getErrors()[0].getMessage().contains('comes from the Ship-To account'), result.getErrors()[0].getMessage());
    }

    @IsTest
    static void orderFromOpportunityIsCorrected() {
        PartnerSyncTestData d = setup();
        Opportunity opp = new Opportunity(Name = 'SO Party Opp', AccountId = d.soldTo.Id, StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30), Purchase_Order_Type__c = 'Standard Order', Sales_Org__c = PartnerSyncTestData.SALES_ORG);
        insert opp;
        // Closed Won copies the Opportunity parties; here the Ship-To is still a Prospect and the Sold-To of the
        // second order is a Prospect too
        Order__c fromOppProspectShipTo = order(d, d.soldTo.Id, d.prospect.Id);
        fromOppProspectShipTo.Opportunity__c = opp.Id;
        Order__c fromOppProspectSoldTo = order(d, d.prospect.Id, d.prospect.Id);
        fromOppProspectSoldTo.Opportunity__c = opp.Id;

        Test.startTest();
        Database.SaveResult[] results = Database.insert(new List<Order__c>{ fromOppProspectShipTo, fromOppProspectSoldTo }, false, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.isTrue(results[0].isSuccess(), 'Order from the Opportunity is still created: ' + results[0].getErrors());
        Assert.isTrue(results[1].isSuccess(), 'Order from the Opportunity is still created: ' + results[1].getErrors());
        Order__c first = [SELECT Sold_to_Party__c, Ship_to_Party__c, Bill_to_Party__c FROM Order__c WHERE Id = :results[0].getId() WITH SYSTEM_MODE];
        Assert.areEqual(d.shipTo.Id, first.Ship_to_Party__c, 'Only synced Ship-To partner is used');
        Assert.areEqual(d.soldTo.Id, first.Bill_to_Party__c, 'No synced Bill-To partner: the Sold-To is used');
        Order__c second = [SELECT Sold_to_Party__c, Ship_to_Party__c FROM Order__c WHERE Id = :results[1].getId() WITH SYSTEM_MODE];
        Assert.isNull(second.Sold_to_Party__c, 'Prospect Sold-To left blank for selection on the Sales Order');
        Assert.isNull(second.Ship_to_Party__c, 'No Ship-To without a Sold-To');
    }

    @IsTest
    static void orderFromOpportunityWithSalesAreaUsesPartnerFunctions() {
        PartnerSyncTestData d = setup();
        Opportunity opp = new Opportunity(Name = 'SO SA Opp', AccountId = d.soldTo.Id, StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30), Purchase_Order_Type__c = 'Standard Order',
            Sales_Org__c = PartnerSyncTestData.SALES_ORG, Sales_Area__c = d.salesArea.Id);
        insert opp;

        Order__c o = order(d, d.soldTo.Id, d.shipTo.Id);
        o.Opportunity__c = opp.Id;
        o.Bill_to_Party__c = d.soldTo.Id;

        Test.startTest();
        Database.SaveResult result = Database.insert(o, false, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.isTrue(result.isSuccess(), 'Order created via Sales Area path: ' + result.getErrors());
        Order__c saved = [SELECT Sold_to_Party__c, Ship_to_Party__c, Bill_to_Party__c FROM Order__c WHERE Id = :result.getId() WITH SYSTEM_MODE];
        Assert.areEqual(d.soldTo.Id, saved.Sold_to_Party__c, 'Sold-To is the Sales Area Account');
        Assert.areEqual(d.shipTo.Id, saved.Ship_to_Party__c, 'Ship-To has SH function on the Sales Area');
        Assert.areEqual(d.soldTo.Id, saved.Bill_to_Party__c, 'Bill-To same as Sold-To is kept');
    }

    @IsTest
    static void partiesLockedOnceInSap() {
        PartnerSyncTestData d = setup();
        Order__c o = order(d, d.soldTo.Id, d.shipTo.Id);
        Database.insert(o, AccessLevel.SYSTEM_MODE);
        Database.update(new Order__c(Id = o.Id, SO_Reference_Id__c = 'SO-1'), AccessLevel.SYSTEM_MODE);

        Test.startTest();
        Database.SaveResult result = Database.update(new Order__c(Id = o.Id, Ship_to_Party__c = d.soldTo.Id), false, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.isFalse(result.isSuccess(), 'Parties cannot change after the order is in SAP');
    }

    @IsTest
    static void integrationUserIsExempt() {
        PartnerSyncTestData d = setup();
        PartnerFunctionSyncService.integrationUserOverride = true;
        Order__c o = order(d, d.soldTo2.Id, d.shipTo.Id);
        o.ShippingAddress__City__s = 'From SAP';

        Test.startTest();
        Database.SaveResult result = Database.insert(o, false, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.isTrue(result.isSuccess(), 'SAP inbound orders keep their own parties / addresses: ' + result.getErrors());
        Assert.areEqual('From SAP', [SELECT ShippingAddress__City__s FROM Order__c WHERE Id = :o.Id WITH SYSTEM_MODE].ShippingAddress__City__s, 'Address untouched');
    }
}