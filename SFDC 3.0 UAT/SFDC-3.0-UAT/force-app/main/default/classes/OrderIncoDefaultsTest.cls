/**
 * SO-09: Order_Before_Save defaults Inco Terms / Inco Location from the Sold-To's active Sales Area
 * (Sold-To + Sales Org + Distribution Channel + Division), for every Sales Org. Sales Org 1100 first gets the SO-05
 * channel / division defaults.
 *  - Terms: filled when blank on insert (a pre-set value is kept); on update recomputed when Sold-To / Org / Channel / Division
 *    change, or filled when blank.
 *  - Location: filled only when blank, never overwritten.
 *  - No Sales Area, or a deactivated one: fields unchanged, save succeeds.
 *
 * Fixture: PartnerSyncTestData (two approved Sold-To branches, each with a 1100/01/00 Sales Area). Extra Sales Areas are inserted
 * in @TestSetup with Skip_Account_Flows__c on so the Sales Group / Office defaults do not depend on the running user.
 * Sales Org 2100 (non-India): soldTo 01/CP FOB/Pune, soldTo2 01/CP CIF/Delhi; soldTo 02/CP is deactivated (EXW/Hidden).
 * soldTo 1100/01/00 carries DAP/Pune for the India case.
 */
@IsTest
private class OrderIncoDefaultsTest {

    static final String ORG = '2100';
    static final String CHANNEL = '01';
    static final String DIVISION = 'CP';

    static Account soldTo() {
        return [SELECT Id FROM Account WHERE Name = 'PS Sold To' LIMIT 1];
    }

    static Account soldTo2() {
        return [SELECT Id FROM Account WHERE Name = 'PS Sold To 2' LIMIT 1];
    }

    @TestSetup
    static void setup() {
        PartnerSyncTestData d = PartnerSyncTestData.create();
        Flow_On_Off_Settings__c skip = new Flow_On_Off_Settings__c(SetupOwnerId = UserInfo.getUserId(), Skip_Account_Flows__c = true);
        insert skip;
        // blank prior terms: no Account-58 re-approval
        Sales_Area__c india = [SELECT Id FROM Sales_Area__c WHERE Id = :d.salesArea.Id];
        india.Inco_Terms__c = 'DAP';
        update india;
        insert new List<Sales_Area__c>{
            area(d.soldTo.Id, ORG, CHANNEL, DIVISION, 'FOB', 'Pune', false),
            area(d.soldTo2.Id, ORG, CHANNEL, DIVISION, 'CIF', 'Delhi', false),
            area(d.soldTo.Id, ORG, '02', DIVISION, 'EXW', 'Hidden', true)
        };
        delete skip;
    }

    static Sales_Area__c area(Id accountId, String org, String channel, String division, String terms, String location, Boolean deactive) {
        return new Sales_Area__c(Account__c = accountId, Sales_Org__c = org, Distribution_Channel__c = channel, Division__c = division,
            Inco_Terms__c = terms, Incoterm_Location__c = location, Deactive__c = deactive);
    }

    static Order__c order(Id soldToId, String channel, String division) {
        return new Order__c(Name = 'SO09 Order', Status__c = 'Open', Sold_to_Party__c = soldToId, Sales_Org__c = ORG,
            Distribution_Channel__c = channel, Division__c = division);
    }

    static Order__c reload(Id orderId) {
        return [
            SELECT Id, Inco_Terms__c, Inco_Location__c, Distribution_Channel__c, Division__c
            FROM Order__c WHERE Id = :orderId WITH SYSTEM_MODE
        ];
    }

    @IsTest
    static void blankTermsAndLocationFilledFromSalesArea() { // AC1 (non-1100 Sales Org)
        Order__c o = order(soldTo().Id, CHANNEL, DIVISION);

        Test.startTest();
        Database.insert(o, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Order__c saved = reload(o.Id);
        Assert.areEqual('FOB', saved.Inco_Terms__c, 'Terms from the Sales Area');
        Assert.areEqual('Pune', saved.Inco_Location__c, 'Location from the Sales Area');
    }

    @IsTest
    static void presetTermsAndLocationAreKept() { // AC2
        Order__c o = order(soldTo().Id, CHANNEL, DIVISION);
        o.Inco_Terms__c = 'CIF';
        o.Inco_Location__c = 'Rotterdam';

        Test.startTest();
        Database.insert(o, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Order__c saved = reload(o.Id);
        Assert.areEqual('CIF', saved.Inco_Terms__c, 'Pre-set terms kept');
        Assert.areEqual('Rotterdam', saved.Inco_Location__c, 'Pre-set location kept');
    }

    @IsTest
    static void presetTermsKeptBlankLocationFilled() { // AC3
        Order__c o = order(soldTo().Id, CHANNEL, DIVISION);
        o.Inco_Terms__c = 'CIF';

        Test.startTest();
        Database.insert(o, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Order__c saved = reload(o.Id);
        Assert.areEqual('CIF', saved.Inco_Terms__c, 'Pre-set terms kept');
        Assert.areEqual('Pune', saved.Inco_Location__c, 'Blank location filled from the Sales Area');
    }

    @IsTest
    static void soldToChangeRecomputesTermsKeepsLocation() { // AC4
        Order__c o = order(soldTo().Id, CHANNEL, DIVISION);
        Database.insert(o, AccessLevel.SYSTEM_MODE);
        Assert.areEqual('FOB', reload(o.Id).Inco_Terms__c, 'Fixture: terms from the first Sold-To');

        Test.startTest();
        Database.update(new Order__c(Id = o.Id, Sold_to_Party__c = soldTo2().Id), AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Order__c saved = reload(o.Id);
        Assert.areEqual('CIF', saved.Inco_Terms__c, 'Terms recomputed from the new Sold-To Sales Area');
        Assert.areEqual('Pune', saved.Inco_Location__c, 'Existing location is never overwritten');
    }

    @IsTest
    static void unrelatedUpdateChangesNothing() { // AC5
        Order__c o = order(soldTo().Id, CHANNEL, DIVISION);
        o.Inco_Terms__c = 'CIF';
        o.Inco_Location__c = 'Rotterdam';
        Database.insert(o, AccessLevel.SYSTEM_MODE);

        Test.startTest();
        Database.update(new Order__c(Id = o.Id, Name = 'SO09 Renamed'), AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Order__c saved = reload(o.Id);
        Assert.areEqual('CIF', saved.Inco_Terms__c, 'Terms untouched (Sales Area would give FOB)');
        Assert.areEqual('Rotterdam', saved.Inco_Location__c, 'Location untouched');
    }

    @IsTest
    static void noSalesAreaLeavesFieldsUnchanged() { // AC6a
        Order__c o = order(soldTo().Id, '04', 'GE'); // no Sales Area for this combination
        o.Inco_Terms__c = 'CIF';

        Test.startTest();
        Database.SaveResult result = Database.insert(o, false, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.isTrue(result.isSuccess(), 'Save must succeed without a Sales Area: ' + result.getErrors());
        Order__c saved = reload(o.Id);
        Assert.areEqual('CIF', saved.Inco_Terms__c, 'Terms unchanged');
        Assert.isNull(saved.Inco_Location__c, 'Location stays blank');
    }

    @IsTest
    static void deactivatedSalesAreaIsIgnored() { // AC6b
        Order__c o = order(soldTo().Id, '02', DIVISION); // only a deactivated Sales Area exists

        Test.startTest();
        Database.SaveResult result = Database.insert(o, false, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Assert.isTrue(result.isSuccess(), 'Save must succeed with only a deactivated Sales Area: ' + result.getErrors());
        Order__c saved = reload(o.Id);
        Assert.isNull(saved.Inco_Terms__c, 'No terms from a deactivated Sales Area');
        Assert.isNull(saved.Inco_Location__c, 'No location from a deactivated Sales Area');
    }

    @IsTest
    static void indiaOrderDefaultsChannelDivisionThenTerms() { // AC7
        Order__c o = new Order__c(Name = 'SO09 India', Status__c = 'Open', Sold_to_Party__c = soldTo().Id, Sales_Org__c = '1100',
            Order_Type__c = 'ZDOM');

        Test.startTest();
        Database.insert(o, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Order__c saved = reload(o.Id);
        Assert.areEqual('01', saved.Distribution_Channel__c, 'SO-05: ZDOM gives channel 01');
        Assert.areEqual('00', saved.Division__c, 'SO-05: blank division gives 00');
        Assert.areEqual('DAP', saved.Inco_Terms__c, 'Terms from the 1100/01/00 Sales Area');
        Assert.areEqual('Pune', saved.Inco_Location__c, 'Location from the 1100/01/00 Sales Area');
    }

    @IsTest
    static void bulkInsertFillsEveryOrder() { // AC8: 251 crosses the 200 trigger chunk
        Id soldToId = soldTo().Id;
        Id soldTo2Id = soldTo2().Id;
        List<Order__c> orders = new List<Order__c>();
        for (Integer i = 0; i < 251; i++) {
            orders.add(order(Math.mod(i, 2) == 0 ? soldToId : soldTo2Id, CHANNEL, DIVISION));
        }

        Test.startTest();
        Database.insert(orders, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Integer fob = 0;
        Integer cif = 0;
        for (Order__c saved : [
            SELECT Sold_to_Party__c, Inco_Terms__c, Inco_Location__c FROM Order__c WHERE Id IN :orders WITH SYSTEM_MODE
        ]) {
            if (saved.Sold_to_Party__c == soldToId) {
                Assert.areEqual('FOB', saved.Inco_Terms__c, 'First Sold-To terms');
                Assert.areEqual('Pune', saved.Inco_Location__c, 'First Sold-To location');
                fob++;
            } else {
                Assert.areEqual('CIF', saved.Inco_Terms__c, 'Second Sold-To terms');
                Assert.areEqual('Delhi', saved.Inco_Location__c, 'Second Sold-To location');
                cif++;
            }
        }
        Assert.areEqual(126, fob, 'Orders of the first Sold-To');
        Assert.areEqual(125, cif, 'Orders of the second Sold-To');
    }

    @IsTest
    static void salesUserGetsDefaults() { // AC9
        User sales = new User(
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'PGP Minimum Access Profile' LIMIT 1].Id,
            Username = 'so09sales@oid-test.example.com', Email = 'so09sales@oid-test.example.com', LastName = 'SO09',
            Alias = 'so09sal', TimeZoneSidKey = 'GMT', LocaleSidKey = 'en_US', EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US'
        );
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert sales;
            PermissionSet ps = new PermissionSet(Name = 'SO09_Test_Access', Label = 'SO09 Test Access');
            insert ps;
            insert new ObjectPermissions(ParentId = ps.Id, SobjectType = 'Order__c', PermissionsCreate = true,
                PermissionsRead = true, PermissionsEdit = true);
            List<FieldPermissions> perms = new List<FieldPermissions>();
            // Sales_Org__c is required: FieldPermissions are rejected for it
            for (String f : new List<String>{ 'Sold_to_Party__c', 'Distribution_Channel__c', 'Division__c', 'Status__c',
                'Inco_Terms__c', 'Inco_Location__c' }) {
                perms.add(new FieldPermissions(ParentId = ps.Id, SobjectType = 'Order__c', Field = 'Order__c.' + f,
                    PermissionsRead = true, PermissionsEdit = true));
            }
            insert perms;
            insert new PermissionSetAssignment(AssigneeId = sales.Id, PermissionSetId = ps.Id);
        }
        Order__c o = order(soldTo().Id, CHANNEL, DIVISION);

        Test.startTest();
        System.runAs(sales) {
            insert o;
        }
        Test.stopTest();

        Order__c saved = reload(o.Id);
        Assert.areEqual('FOB', saved.Inco_Terms__c, 'Terms filled for a non-admin user');
        Assert.areEqual('Pune', saved.Inco_Location__c, 'Location filled for a non-admin user');
    }
}