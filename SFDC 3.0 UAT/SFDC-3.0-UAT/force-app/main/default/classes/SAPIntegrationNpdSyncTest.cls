@IsTest
private class SAPIntegrationNpdSyncTest {

    @IsTest
    static void allFieldsFilledGivesNoMessage() {
        Opportunity opp = new Opportunity(
            Sales_Org__c = '1100',
            Division__c = '00',
            Ship_to_Party__c = '001000000000001'
        );
        Assert.isNull(SAPIntegration.getNpdSyncMissingFieldsMessage(opp));
    }

    @IsTest
    static void oneMissingFieldIsNamed() {
        Opportunity opp = new Opportunity(Sales_Org__c = '1100', Division__c = '00');
        Assert.areEqual(
            'Fill in Ship to Party before syncing to SAP.',
            SAPIntegration.getNpdSyncMissingFieldsMessage(opp)
        );
    }

    @IsTest
    static void twoMissingFieldsAreNamed() {
        Opportunity opp = new Opportunity(Sales_Org__c = '1100');
        Assert.areEqual(
            'Fill in Division and Ship to Party before syncing to SAP.',
            SAPIntegration.getNpdSyncMissingFieldsMessage(opp)
        );
    }

    @IsTest
    static void allMissingFieldsAreNamed() {
        Assert.areEqual(
            'Fill in Sales Org, Division and Ship to Party before syncing to SAP.',
            SAPIntegration.getNpdSyncMissingFieldsMessage(new Opportunity())
        );
    }
}