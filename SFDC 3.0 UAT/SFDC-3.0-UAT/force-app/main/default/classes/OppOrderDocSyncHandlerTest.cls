@IsTest
private class OppOrderDocSyncHandlerTest {

    @TestSetup
    static void setup() {
        Account acc = new Account(
            Name = 'Opp Order Doc Account',
            Country__c = 'IN',
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Branch').getRecordTypeId()
        );
        insert acc;
        insert new Opportunity(
            Name = 'Opp Order Doc Opportunity',
            AccountId = acc.Id,
            RecordTypeId = Schema.SObjectType.Opportunity.getRecordTypeInfosByDeveloperName().get('Existing_Product_Accessories').getRecordTypeId(),
            StageName = 'Prospect',
            Status__c = 'Gathering Inputs',
            CloseDate = Date.today().addDays(30)
        );
    }

    private static Opportunity getOpp() {
        return [SELECT Id, AccountId FROM Opportunity WHERE Name = 'Opp Order Doc Opportunity' LIMIT 1];
    }

    private static Order__c createOrder(Opportunity opp) {
        Order__c ord = new Order__c(
            Name = 'Opp Order Doc Order',
            Account__c = opp.AccountId,
            Opportunity__c = opp.Id,
            Sales_Org__c = Order__c.Sales_Org__c.getDescribe().getPicklistValues()[0].getValue()
        );
        insert ord;
        return ord;
    }

    private static void uploadFile(String title, Id recordId) {
        insert new ContentVersion(
            Title = title,
            PathOnClient = title + '.pdf',
            VersionData = Blob.valueOf(title),
            FirstPublishLocationId = recordId
        );
    }

    private static Set<String> fileTitles(Id recordId) {
        Set<String> titles = new Set<String>();
        for (ContentDocumentLink cdl : [
            SELECT ContentDocument.Title
            FROM ContentDocumentLink
            WHERE LinkedEntityId = :recordId
        ]) {
            titles.add(cdl.ContentDocument.Title);
        }
        return titles;
    }

    // Closed Won path: the Order is created after the files are already on the Opportunity
    @IsTest
    static void onlyOpportunityFilesGoToNewOrder() {
        Opportunity opp = getOpp();
        uploadFile('Account Doc', opp.AccountId);
        uploadFile('PO Doc', opp.Id);
        Assert.areEqual(new Set<String>{ 'Account Doc', 'PO Doc' }, fileTitles(opp.Id), 'Account file still flows to the Opportunity');
        Order__c ord = createOrder(opp);

        Test.startTest();
        OppOrderDocSyncHandler.syncExistingDocsToOrders(new Map<Id, Id>{ opp.Id => ord.Id });
        Test.stopTest();

        Assert.areEqual(new Set<String>{ 'PO Doc' }, fileTitles(ord.Id), 'Only the file added on the Opportunity goes to the Order');
    }

    // Trigger path: files added while the Order already exists
    @IsTest
    static void onlyOpportunityFilesGoToExistingOrder() {
        Opportunity opp = getOpp();
        Order__c ord = createOrder(opp);

        Test.startTest();
        uploadFile('Account Doc', opp.AccountId);
        uploadFile('PO Doc', opp.Id);
        Test.stopTest();

        Assert.areEqual(new Set<String>{ 'Account Doc', 'PO Doc' }, fileTitles(opp.Id), 'Account file still flows to the Opportunity');
        Assert.areEqual(new Set<String>{ 'PO Doc' }, fileTitles(ord.Id), 'Only the file added on the Opportunity goes to the Order');
    }

    // Lead files carry over to the Opportunity on convert and stay linked to the Lead, Account or Contact
    @IsTest
    static void fileAlsoLinkedToContactDoesNotGoToOrder() {
        Opportunity opp = getOpp();
        Contact con = new Contact(LastName = 'Doc Contact', AccountId = opp.AccountId);
        insert con;
        uploadFile('Contact Doc', con.Id);
        Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Title = 'Contact Doc' LIMIT 1].ContentDocumentId;
        Order__c ord = createOrder(opp);

        Test.startTest();
        insert new ContentDocumentLink(ContentDocumentId = docId, LinkedEntityId = opp.Id, ShareType = 'V', Visibility = 'AllUsers');
        Test.stopTest();

        Assert.isTrue(fileTitles(opp.Id).contains('Contact Doc'), 'File is on the Opportunity');
        Assert.isTrue(fileTitles(ord.Id).isEmpty(), 'Inherited file is not copied to the Order');
    }
}