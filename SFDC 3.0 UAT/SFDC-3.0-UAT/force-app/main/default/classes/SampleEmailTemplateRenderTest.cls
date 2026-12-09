/**
 * Renders the four Sample Request email templates (Sample_Request_New / _Cancelled / _Dispatched,
 * Sample_Dispatch_Customer) with a fully filled and a bare record. PageReference.getContent() is
 * not allowed in tests, so Messaging.renderStoredEmailTemplate is used.
 */
@IsTest
private class SampleEmailTemplateRenderTest {

    private static final List<String> TEMPLATES = new List<String>{
        'Sample_Request_New', 'Sample_Request_Cancelled', 'Sample_Request_Dispatched', 'Sample_Dispatch_Customer'
    };

    @TestSetup
    static void setup() {
        SampleRequestEmailTestData.createBase();
        Sample_Request__c full = SampleRequestEmailTestData.request('Dispatched', SampleRequestEmailTestData.PLANT);
        full.Material_Number__c = 'MAT-RENDER-1';
        full.Courier_Service_Provider__c = 'BlueDart';
        full.Tracking_Number__c = 'TRK-RENDER-1';
        full.Tracking_Link__c = 'https://track.example.com/abc';
        full.Dispatch_Due_Date__c = Date.newInstance(2026, 11, 5);
        full.Street_2__c = 'Block B';
        full.Region__c = 'Maharashtra';
        full.Country__c = 'India';
        full.Additional_Email__c = 'extra@test.com';
        full.Remarks__c = 'Handle with care';

        Sample_Request__c bare = SampleRequestEmailTestData.bareRequest('Draft');
        bare.Tracking_Link__c = 'ftp://files.example.com/track';
        insert new List<Sample_Request__c>{ full, bare };
    }

    private static Id fullId() {
        return [SELECT Id FROM Sample_Request__c WHERE Material_Number__c = 'MAT-RENDER-1' LIMIT 1].Id;
    }

    private static Id bareId() {
        return [SELECT Id FROM Sample_Request__c WHERE Material_Number__c = null LIMIT 1].Id;
    }

    private static Messaging.SingleEmailMessage render(String developerName, Id recordId) {
        Id tplId = [SELECT Id FROM EmailTemplate WHERE DeveloperName = :developerName LIMIT 1].Id;
        return Messaging.renderStoredEmailTemplate(tplId, UserInfo.getUserId(), recordId);
    }

    @IsTest
    static void allTemplatesRenderHtmlAndPlainTextWithFullRecord() {
        Id recId = fullId();
        String name = [SELECT Name FROM Sample_Request__c WHERE Id = :recId].Name;
        for (String developerName : TEMPLATES) {
            Messaging.SingleEmailMessage msg = render(developerName, recId);
            Assert.isTrue(String.isNotBlank(msg.getHtmlBody()), developerName + ' html');
            Assert.isTrue(String.isNotBlank(msg.getPlainTextBody()), developerName + ' plain text');
            Assert.isTrue(String.isNotBlank(msg.getSubject()), developerName + ' subject');
        }
        Assert.isTrue(render('Sample_Request_New', recId).getSubject().contains('MAT-RENDER-1'), 'subject has material');
        Assert.isTrue(render('Sample_Request_New', recId).getSubject().contains(name), 'subject has request name');
    }

    @IsTest
    static void internalTemplatesShowPlantNameAndReadableDispatchDate() {
        Id recId = fullId();
        String plantLabel = GenericUtility.getPicklistValueToLabelMap(Sample_Request__c.Plant__c)
            .get(SampleRequestEmailTestData.PLANT);
        for (String developerName : new List<String>{ 'Sample_Request_New', 'Sample_Request_Cancelled', 'Sample_Request_Dispatched' }) {
            Messaging.SingleEmailMessage msg = render(developerName, recId);
            Assert.isTrue(msg.getHtmlBody().contains(plantLabel.escapeHtml4()), developerName + ' html shows the plant name');
            Assert.isTrue(msg.getPlainTextBody().contains(plantLabel), developerName + ' plain text shows the plant name');
        }
        Messaging.SingleEmailMessage dispatched = render('Sample_Request_Dispatched', recId);
        Assert.isTrue(dispatched.getHtmlBody().contains('5 Nov 2026'), 'dispatch date as D Mon YYYY');
        Assert.isTrue(dispatched.getPlainTextBody().contains('5 Nov 2026'), 'plain text dispatch date as D Mon YYYY');
    }

    @IsTest
    static void dispatchTemplatesRenderHttpTrackingLinkAsLink() {
        Id recId = fullId();
        for (String developerName : new List<String>{ 'Sample_Request_Dispatched', 'Sample_Dispatch_Customer' }) {
            Messaging.SingleEmailMessage msg = render(developerName, recId);
            Assert.isTrue(msg.getHtmlBody().contains('href="https://track.example.com/abc"'), developerName + ' http link rendered as link');
            Assert.isTrue(msg.getPlainTextBody().contains('TRK-RENDER-1'), developerName + ' tracking number');
        }
    }

    @IsTest
    static void allTemplatesRenderWithNullFields() {
        Id recId = bareId();
        for (String developerName : TEMPLATES) {
            Messaging.SingleEmailMessage msg = render(developerName, recId);
            Assert.isTrue(String.isNotBlank(msg.getHtmlBody()), developerName + ' html with null fields');
            Assert.isTrue(String.isNotBlank(msg.getPlainTextBody()), developerName + ' plain text with null fields');
        }
    }

    @IsTest
    static void nonHttpTrackingLinkIsNotRenderedAsLink() {
        Id recId = bareId();
        for (String developerName : new List<String>{ 'Sample_Request_Dispatched', 'Sample_Dispatch_Customer' }) {
            Messaging.SingleEmailMessage msg = render(developerName, recId);
            Assert.isFalse(msg.getHtmlBody().contains('href="ftp'), developerName + ' must not link a non-http(s) tracking link');
        }
    }

    @IsTest
    static void customerTemplateUsesCustomerFooterAndInternalOnesDoNot() {
        Id recId = fullId();
        Assert.isTrue(render('Sample_Dispatch_Customer', recId).getHtmlBody().contains('Please reply to this email'),
            'customer footer invites a reply');
        for (String developerName : new List<String>{ 'Sample_Request_New', 'Sample_Request_Cancelled', 'Sample_Request_Dispatched' }) {
            Assert.isTrue(render(developerName, recId).getHtmlBody().contains('Please do not reply'),
                developerName + ' internal footer');
        }
    }
}