/**
 * [NEW - Configure Quote] Tests for ProductPackingService.getPacking.
 */
@isTest
private class ProductPackingServiceTest {

    @isTest
    static void packingFromUom() {
        // The org's Product2Trigger creates standard pricebook entries on insert, so activate it first.
        update new Pricebook2(Id = Test.getStandardPricebookId(), IsActive = true);

        Product2 pEa = new Product2(Name = 'EA bottle', ProductCode = 'TESTEA1', IsActive = true,
            Base_Unit_of_Measure__c = 'EA');
        Product2 pNonEa = new Product2(Name = 'KG bottle', ProductCode = 'TESTKG1', IsActive = true,
            Base_Unit_of_Measure__c = 'KG');
        insert new List<Product2>{ pEa, pNonEa };

        List<Unit_of_Measure_Details__c> rows = new List<Unit_of_Measure_Details__c>{
            // EA product: two real pallets, one frame (PLO, excluded), a pack and a TRY (ignored)
            new Unit_of_Measure_Details__c(Product__c = pEa.Id, Alternative_UOM__c = 'PAL',
                Numerator__c = 100, Denominator__c = 1, Height__c = 1034, Dimension_Unit__c = 'MM',
                Gross_Weight__c = 240, Unit_of_Weight__c = 'KG'),
            new Unit_of_Measure_Details__c(Product__c = pEa.Id, Alternative_UOM__c = 'PL1',
                Numerator__c = 600, Denominator__c = 1, Height__c = 0, Gross_Weight__c = 0),
            new Unit_of_Measure_Details__c(Product__c = pEa.Id, Alternative_UOM__c = 'PLO',
                Numerator__c = 50, Denominator__c = 1),
            new Unit_of_Measure_Details__c(Product__c = pEa.Id, Alternative_UOM__c = 'PAC',
                Numerator__c = 30, Denominator__c = 1),
            new Unit_of_Measure_Details__c(Product__c = pEa.Id, Alternative_UOM__c = 'TRY',
                Numerator__c = 99, Denominator__c = 1),
            // pack with a non-whole ratio -> pieces must be null
            new Unit_of_Measure_Details__c(Product__c = pEa.Id, Alternative_UOM__c = 'CAR',
                Numerator__c = 5, Denominator__c = 2),
            // non-EA product: must be excluded entirely
            new Unit_of_Measure_Details__c(Product__c = pNonEa.Id, Alternative_UOM__c = 'PAL',
                Numerator__c = 100, Denominator__c = 1)
        };
        insert rows;

        Test.startTest();
        Map<String, ProductPackingService.Packing> out =
            ProductPackingService.getPacking(new Set<Id>{ pEa.Id, pNonEa.Id });
        Test.stopTest();

        System.assert(out.containsKey(pEa.Id), 'EA product should have packing');
        System.assert(!out.containsKey(pNonEa.Id), 'non-EA product should be excluded');

        ProductPackingService.Packing pk = out.get(pEa.Id);
        System.assertEquals(2, pk.pallets.size(), 'PAL + PL1 only (PLO excluded)');

        ProductPackingService.Pallet pal = null;
        for (ProductPackingService.Pallet x : pk.pallets) { if (x.code == 'PAL') { pal = x; } }
        System.assertNotEquals(null, pal);
        System.assertEquals(100, pal.pieces);
        System.assertEquals(1034, pal.height);
        System.assertEquals('MM', pal.heightUnit);
        System.assertEquals(240, pal.weight);
        System.assertEquals('KG', pal.weightUnit);

        ProductPackingService.Pallet pl1 = null;
        for (ProductPackingService.Pallet x : pk.pallets) { if (x.code == 'PL1') { pl1 = x; } }
        System.assertEquals(null, pl1.height, '0 height treated as blank');
        System.assertEquals(null, pl1.weight, '0 weight treated as blank');

        // PAC present -> pieces per pack = 30 (CAR ignored because PAC wins)
        System.assertEquals(30, pk.piecesPerPack);
    }

    @isTest
    static void emptyAndNull() {
        System.assertEquals(0, ProductPackingService.getPacking(null).size());
        System.assertEquals(0, ProductPackingService.getPacking(new Set<Id>()).size());
    }
}