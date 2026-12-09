@IsTest
private class OLIPackagingStyleDefaultTest {
    @IsTest
    static void testPackagingStyleCopiedFromProduct() {
        Product2 prod = new Product2(
            Name = 'Test Bottle',
            Packaging_Style__c = 'Shrink',
            IsActive = true
        );
        insert prod;

        Id stdPbId = Test.getStandardPricebookId();
        PricebookEntry pbe = new PricebookEntry(
            Pricebook2Id = stdPbId,
            Product2Id = prod.Id,
            UnitPrice = 100,
            IsActive = true
        );
        insert pbe;

        Opportunity opp = new Opportunity(
            Name = 'Test Opp',
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30)
        );
        insert opp;

        OpportunityLineItem oli = new OpportunityLineItem(
            OpportunityId = opp.Id,
            PricebookEntryId = pbe.Id,
            Quantity = 1,
            UnitPrice = 100
        );
        insert oli;

        oli = [SELECT Packaging_Style__c FROM OpportunityLineItem WHERE Id = :oli.Id];
        Assert.areEqual('Shrink', oli.Packaging_Style__c, 'Packaging style should be copied from product');
    }

    @IsTest
    static void testPackagingStyleChangeBlocked() {
        Product2 prod = new Product2(
            Name = 'Test Bottle 2',
            Packaging_Style__c = 'Box',
            IsActive = true
        );
        insert prod;

        Id stdPbId = Test.getStandardPricebookId();
        PricebookEntry pbe = new PricebookEntry(
            Pricebook2Id = stdPbId,
            Product2Id = prod.Id,
            UnitPrice = 50,
            IsActive = true
        );
        insert pbe;

        Opportunity opp = new Opportunity(
            Name = 'Test Opp 2',
            StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30)
        );
        insert opp;

        OpportunityLineItem oli = new OpportunityLineItem(
            OpportunityId = opp.Id,
            PricebookEntryId = pbe.Id,
            Quantity = 1,
            UnitPrice = 50
        );
        insert oli;

        oli = [SELECT Id, Packaging_Style__c FROM OpportunityLineItem WHERE Id = :oli.Id];
        Assert.areEqual('Box', oli.Packaging_Style__c);

        oli.Packaging_Style__c = 'Tray';
        try {
            update oli;
            Assert.fail('Should have thrown validation error');
        } catch (DmlException e) {
            Assert.isTrue(e.getMessage().contains('Packaging Style cannot be changed'), 'Expected packaging change error');
        }
    }
}