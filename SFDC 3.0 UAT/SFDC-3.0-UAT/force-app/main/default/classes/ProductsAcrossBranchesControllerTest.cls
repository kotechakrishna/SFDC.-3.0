@isTest
private class ProductsAcrossBranchesControllerTest {

    private static Account makeAccount(String name, Id parentId) {
        Account a = new Account(Name = name, Country__c = 'IN');
        if (parentId != null) a.ParentId = parentId;
        insert a;
        return a;
    }

    @isTest
    static void returnsEmptyWhenAccountHasNoParent() {
        Account a = makeAccount('Standalone Branch', null);

        Test.startTest();
        List<ProductsAcrossBranchesController.BranchProducts> r =
            ProductsAcrossBranchesController.getProductsByBranch(a.Id);
        Test.stopTest();

        System.assertEquals(0, r.size(), 'Account with no parent should return empty');
    }

    @isTest
    static void returnsEmptyWhenNullAccountId() {
        Test.startTest();
        List<ProductsAcrossBranchesController.BranchProducts> r =
            ProductsAcrossBranchesController.getProductsByBranch(null);
        Test.stopTest();

        System.assertEquals(0, r.size(), 'Null accountId should return empty');
    }

    @isTest
    static void returnsSiblingProductsWithMaterialNumber() {
        Account parent = makeAccount('Parent Entity', null);
        Account current = makeAccount('Branch A', parent.Id);
        Account sibling = makeAccount('Branch B', parent.Id);

        Id pbId = Test.getStandardPricebookId();

        Product2 p = new Product2(Name = 'Bottle 500ml', ProductCode = 'MAT-001', IsActive = true);
        insert p;

        PricebookEntry pbe = new PricebookEntry(
            Pricebook2Id = pbId, Product2Id = p.Id,
            UnitPrice = 10, IsActive = true
        );
        insert pbe;

        Opportunity o = new Opportunity(
            Name = 'Sibling Opp', AccountId = sibling.Id,
            StageName = 'Closed Won', CloseDate = Date.today(),
            Pricebook2Id = pbId
        );
        insert o;

        insert new OpportunityLineItem(
            OpportunityId = o.Id, PricebookEntryId = pbe.Id,
            Quantity = 1, UnitPrice = 10
        );

        Test.startTest();
        List<ProductsAcrossBranchesController.BranchProducts> r =
            ProductsAcrossBranchesController.getProductsByBranch(current.Id);
        Test.stopTest();

        System.assertEquals(1, r.size(), 'Should return the one sibling branch');
        System.assertEquals(1, r[0].products.size(), 'Should return one product');
        System.assertEquals('Bottle 500ml', r[0].products[0].name);
        System.assertEquals('MAT-001', r[0].products[0].materialNumber);
    }
}