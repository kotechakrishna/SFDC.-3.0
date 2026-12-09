@isTest
public class RequestDocumentsActionTest {

    @testSetup
    static void setup() {
        Account acc = new Account(Name = 'Test Branch Account', Country__c = 'IN', Customer_EmailId__c = 'customer@example.com');
        insert acc;

        Contact con = new Contact(FirstName = 'Test', LastName = 'Contact', Email = 'testcontact@example.com', AccountId = acc.Id);
        insert con;
    }

    @isTest
    static void testSendWithCustomerEmailAndContact() {
        Account acc = [SELECT Id FROM Account WHERE Name = 'Test Branch Account' LIMIT 1];

        Test.startTest();
        List<String> results = RequestDocumentsAction.sendRequestForDocumentsEmail(new List<Id>{ acc.Id });
        Test.stopTest();

        System.assert(!results.isEmpty(), 'Expected a result message from the email send action.');
    }

    @isTest
    static void testSendWithCustomerEmailOnly() {
        Account acc = new Account(Name = 'Customer Email Only', Country__c = 'IN', Customer_EmailId__c = 'custonly@example.com');
        insert acc;

        Test.startTest();
        List<String> results = RequestDocumentsAction.sendRequestForDocumentsEmail(new List<Id>{ acc.Id });
        Test.stopTest();

        System.assert(!results.isEmpty(), 'Expected a result message.');
        System.assertEquals('Document request email sent successfully.', results[0]);
    }

    @isTest
    static void testSendWithContactFallback() {
        Account acc = new Account(Name = 'Contact Fallback', Country__c = 'IN');
        insert acc;
        insert new Contact(FirstName = 'Fallback', LastName = 'Contact', Email = 'fallback@example.com', AccountId = acc.Id);

        Test.startTest();
        List<String> results = RequestDocumentsAction.sendRequestForDocumentsEmail(new List<Id>{ acc.Id });
        Test.stopTest();

        System.assert(!results.isEmpty(), 'Expected a result message.');
        System.assertEquals('Document request email sent successfully.', results[0]);
    }

    @isTest
    static void testAccountWithoutEmailOrContact() {
        Account acc = new Account(Name = 'No Email Account', Country__c = 'IN');
        insert acc;

        Test.startTest();
        List<String> results = RequestDocumentsAction.sendRequestForDocumentsEmail(new List<Id>{ acc.Id });
        Test.stopTest();

        System.assertEquals(1, results.size());
        System.assert(results[0].contains('No customer email or contact'), 'Expected a no-email message.');
    }
}