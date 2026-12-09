/**
 * Sample_Request_After_Save emails: each path calls EmailServiceController.sendTemplatedEmails
 * (one Messaging.sendEmail call per flow batch). Sends are counted with Limits.getEmailInvocations()
 * deltas; send problems are logged to Error_Log__c, so every positive path also asserts no log.
 */
@IsTest
private class SampleRequestEmailFlowTest {

    private static final String PLANT = SampleRequestEmailTestData.PLANT;

    @TestSetup
    static void setup() {
        SampleRequestEmailTestData.createBase();
    }

    private static Sample_Request__c insertRequest(String status, String plant) {
        Sample_Request__c sr = SampleRequestEmailTestData.request(status, plant);
        insert sr;
        return sr;
    }

    // AC1 - flow path 1: Requested on insert -> new-request email to the Sample Manager
    @IsTest
    static void requestedOnInsertSendsOneEmail() {
        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        insertRequest('Requested', PLANT);
        Assert.areEqual(1, Limits.getEmailInvocations() - before, 'one templated send for the new request');
        Test.stopTest();
        Assert.areEqual(0, SampleRequestEmailTestData.errorLogCount(), 'no send failure logged');
    }

    // AC2 - flow path 2: update into Requested
    @IsTest
    static void updateIntoRequestedSendsOneEmail() {
        Sample_Request__c sr = insertRequest('Draft', PLANT);
        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        sr.Status__c = 'Requested';
        update sr;
        Assert.areEqual(1, Limits.getEmailInvocations() - before, 'one send when Status changes to Requested');
        Test.stopTest();
        Assert.areEqual(0, SampleRequestEmailTestData.errorLogCount(), 'no send failure logged');
    }

    // AC3 - flow path 3: Cancelled
    @IsTest
    static void updateToCancelledSendsOneEmail() {
        Sample_Request__c sr = insertRequest('Draft', PLANT);
        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        sr.Status__c = 'Cancelled';
        update sr;
        Assert.areEqual(1, Limits.getEmailInvocations() - before, 'one cancellation send');
        Test.stopTest();
        Assert.areEqual(0, SampleRequestEmailTestData.errorLogCount(), 'no send failure logged');
    }

    // AC4 - flow path 4: Dispatched -> email to the requester
    @IsTest
    static void updateToDispatchedSendsOneEmailToRequester() {
        Sample_Request__c sr = insertRequest('Requested', PLANT);
        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        sr.Status__c = 'Dispatched';
        update sr;
        Assert.areEqual(1, Limits.getEmailInvocations() - before, 'one dispatch send');
        Test.stopTest();
        Assert.areEqual(0, SampleRequestEmailTestData.errorLogCount(), 'no send failure logged');
    }

    // AC5 - flow path 5: updates that do not change into a mailed status send nothing
    @IsTest
    static void noOpUpdatesSendNothing() {
        Sample_Request__c requested = insertRequest('Requested', PLANT);
        Sample_Request__c dispatched = insertRequest('Dispatched', PLANT);
        Sample_Request__c draft = insertRequest('Draft', PLANT);
        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        requested.Remarks__c = 'edited';
        dispatched.Remarks__c = 'edited';
        draft.Remarks__c = 'edited';
        update new List<Sample_Request__c>{ requested, dispatched, draft };
        Assert.areEqual(0, Limits.getEmailInvocations() - before,
            'same-status updates (Requested/Dispatched/Draft) send nothing');
        Test.stopTest();
    }

    @IsTest
    static void moveToUnmailedStatusSendsNothing() {
        Sample_Request__c sr = insertRequest('Requested', PLANT);
        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        sr.Status__c = 'Delivered';
        update sr;
        Assert.areEqual(0, Limits.getEmailInvocations() - before, 'Delivered is not mailed');
        Test.stopTest();
    }

    @IsTest
    static void draftInsertSendsNothing() {
        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        insertRequest('Draft', PLANT);
        Assert.areEqual(0, Limits.getEmailInvocations() - before, 'Draft insert is not mailed');
        Test.stopTest();
    }

    @IsTest
    static void requestedWithoutManagerMappingSendsNothing() {
        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        insertRequest('Requested', '9120'); // no User_Matrix__c row for this plant
        Assert.areEqual(0, Limits.getEmailInvocations() - before, 'no mapped Sample Manager, no send');
        Test.stopTest();
    }

    @IsTest
    static void skipSamplesFlowSettingSuppressesAllEmails() {
        insert new Flow_On_Off_Settings__c(SetupOwnerId = UserInfo.getOrganizationId(), Skip_Samples_Flow__c = true);
        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        Sample_Request__c sr = insertRequest('Requested', PLANT);
        sr.Status__c = 'Cancelled';
        update sr;
        sr.Status__c = 'Dispatched';
        update sr;
        Assert.areEqual(0, Limits.getEmailInvocations() - before, 'Skip_Samples_Flow__c suppresses every path');
        Test.stopTest();
    }

    @IsTest
    static void bulk200RequestedInsertSendsInOneCall() {
        List<Sample_Request__c> rows = new List<Sample_Request__c>();
        for (Integer i = 0; i < 200; i++) {
            rows.add(SampleRequestEmailTestData.request('Requested', PLANT));
        }
        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        insert rows;
        Assert.areEqual(1, Limits.getEmailInvocations() - before, '200 records, one bulkified send call');
        Test.stopTest();
        Assert.areEqual(200, [SELECT COUNT() FROM Sample_Request__c WHERE Status__c = 'Requested'], 'all inserted');
        Assert.areEqual(0, SampleRequestEmailTestData.errorLogCount(), 'no send failure logged');
    }

    @IsTest
    static void bulk200UpdateToDispatchedSendsInOneCall() {
        List<Sample_Request__c> rows = new List<Sample_Request__c>();
        for (Integer i = 0; i < 200; i++) {
            rows.add(SampleRequestEmailTestData.request('Draft', PLANT));
        }
        insert rows;
        for (Sample_Request__c sr : rows) {
            sr.Status__c = 'Dispatched';
        }
        Test.startTest();
        Integer before = Limits.getEmailInvocations();
        update rows;
        Assert.areEqual(1, Limits.getEmailInvocations() - before, '200 records, one bulkified send call');
        Test.stopTest();
        Assert.areEqual(0, SampleRequestEmailTestData.errorLogCount(), 'no send failure logged');
    }
}