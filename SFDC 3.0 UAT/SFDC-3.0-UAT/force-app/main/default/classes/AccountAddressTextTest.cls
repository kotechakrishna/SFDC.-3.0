@IsTest
private class AccountAddressTextTest {

    private static String firstValue(List<Schema.PicklistEntry> entries, String startsWith) {
        for (Schema.PicklistEntry e : entries) {
            if (e.isActive() && (startsWith == null || e.getValue().startsWith(startsWith))) {
                return e.getValue();
            }
        }
        return null;
    }

    private static String labelOf(List<Schema.PicklistEntry> entries, String value) {
        for (Schema.PicklistEntry e : entries) {
            if (e.getValue() == value) {
                return e.getLabel();
            }
        }
        return value;
    }

    private static Account addressOf(Id accountId) {
        return [
            SELECT Id, Address_Line_1__c, Address_Line_2__c, Address_Line_3__c, House_Number__c,
                Zip_Postal_Code__c, City__c, Country__c, Region_SAP__c
            FROM Account WHERE Id = :accountId WITH SYSTEM_MODE
        ];
    }

    @IsTest
    static void linesFollowTheAccountPageOrderWithNames() {
        List<Schema.PicklistEntry> countries = Account.Country__c.getDescribe().getPicklistValues();
        List<Schema.PicklistEntry> regions = Account.Region_SAP__c.getDescribe().getPicklistValues();
        String region = firstValue(regions, null);
        String country = region.substringBefore('_');

        Account a = new Account(Address_Line_1__c = 'Test Road', Address_Line_2__c = 'Industrial Estate',
            Address_Line_3__c = 'Makarpura', House_Number__c = '12', Zip_Postal_Code__c = '390010', City__c = 'Vadodara',
            Country__c = country, Region_SAP__c = region);

        Test.startTest();
        List<String> lines = AccountAddressText.lines(a);
        Test.stopTest();

        Assert.areEqual(new List<String>{
            'Industrial Estate, Makarpura',
            'Test Road 12',
            '390010 Vadodara',
            labelOf(regions, region) + ', ' + labelOf(countries, country)
        }, lines, 'Street 2, Street 3 / Street House Number / Postal Code City / Region, Country');
    }

    @IsTest
    static void blankPartsAndLinesAreLeftOut() {
        Account a = new Account(Address_Line_3__c = 'Makarpura', City__c = 'Vadodara');

        Test.startTest();
        List<String> lines = AccountAddressText.lines(a);
        Test.stopTest();

        Assert.areEqual(new List<String>{ 'Makarpura', 'Vadodara' }, lines, 'Only filled parts are shown');
    }

    @IsTest
    static void quoteGetsBillToAndShipToText() {
        PartnerSyncTestData d = PartnerSyncTestData.create();
        Opportunity opp = new Opportunity(Name = 'Address Text Opp', AccountId = d.soldTo.Id, StageName = 'Prospecting',
            CloseDate = Date.today().addDays(30), Purchase_Order_Type__c = 'Standard Order', Sales_Org__c = PartnerSyncTestData.SALES_ORG);
        Database.insert(opp, AccessLevel.SYSTEM_MODE);
        Quote q = new Quote(Name = 'Address Text Quote', OpportunityId = opp.Id,
            Bill_To_Party__c = d.soldTo.Id, Ship_To_Party__c = d.shipTo.Id);

        Test.startTest();
        Database.insert(q, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Quote saved = [SELECT Bill_To_Party__c, Ship_To_Party__c, Bill_To_Address_Text__c, Ship_To_Address_Text__c
            FROM Quote WHERE Id = :q.Id WITH SYSTEM_MODE];
        Assert.isNotNull(saved.Bill_To_Party__c, 'Quote has a Bill-To');
        Assert.areEqual(String.join(AccountAddressText.lines(addressOf(saved.Bill_To_Party__c)), QuoteAddressFill.LINE_SEPARATOR),
            saved.Bill_To_Address_Text__c, 'Bill To text from the Bill-To account');
        Assert.areEqual(String.join(AccountAddressText.lines(addressOf(saved.Ship_To_Party__c)), QuoteAddressFill.LINE_SEPARATOR),
            saved.Ship_To_Address_Text__c, 'Ship To text from the Ship-To account');
    }

    @IsTest
    static void orderGetsBillToAndShipToText() {
        PartnerSyncTestData d = PartnerSyncTestData.create();
        Partner_Function__c pf = PartnerSyncTestData.partner(d.salesArea.Id, d.shipTo.Id, 'SH');
        insert pf;
        PartnerFunctionSyncService.markSynced(d.soldTo.Id, new Set<Id>{ pf.Id });
        Order__c o = new Order__c(Name = 'SO Address Text', Status__c = 'Open', Sold_to_Party__c = d.soldTo.Id,
            Ship_to_Party__c = d.shipTo.Id, Bill_to_Party__c = d.soldTo.Id, Sales_Org__c = PartnerSyncTestData.SALES_ORG,
            Distribution_Channel__c = PartnerSyncTestData.CHANNEL, Division__c = PartnerSyncTestData.DIVISION);

        Test.startTest();
        Database.insert(o, AccessLevel.SYSTEM_MODE);
        Test.stopTest();

        Order__c saved = [SELECT Bill_To_Address__c, Ship_To_Address__c FROM Order__c WHERE Id = :o.Id WITH SYSTEM_MODE];
        Assert.areEqual(String.join(AccountAddressText.lines(addressOf(d.soldTo.Id)), '\n'), saved.Bill_To_Address__c,
            'Bill To Address from the Bill-To account');
        Assert.areEqual(String.join(AccountAddressText.lines(addressOf(d.shipTo.Id)), '\n'), saved.Ship_To_Address__c,
            'Ship To Address from the Ship-To account');
    }
}