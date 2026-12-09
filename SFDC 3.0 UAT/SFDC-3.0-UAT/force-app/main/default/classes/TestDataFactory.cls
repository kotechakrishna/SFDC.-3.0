@isTest
public class TestDataFactory {
    public static Account createAccountAndOpportunity() {
        Account acc = new Account(Name='TestAccount');
        insert acc;
        
        Opportunity opp = new Opportunity(
            Name = acc.Name + 'TestOpportunity',
            StageName = 'Prospecting',
            CloseDate = System.today().addMonths(1),
            AccountId = acc.Id);
        insert opp;
        Quote qt = new Quote(
            OpportunityId = opp.Id,
            Name = 'Test Quote',
            Status = 'Draft'
        );
        insert qt;
        
        //insert opp;
        return acc;
    }
public static Contact createSampleContact() {
        Contact c = new Contact();
        c.FirstName = 'true';
        c.LastName = 'Test';
        insert c;
        return c;
    }
 // Utility method to create a Lead record
    public static Lead createTestLead() {
        Lead lrec = new Lead();
        lrec.FirstName = 'Test';
        lrec.LastName = 'Lead 01';
        lrec.Company = 'ABC company';
        lrec.Country__c = 'India';
        lrec.LOB__c = 'CP';
        lrec.Region__c = 'Goa';
        lrec.Lead_Type__c = 'New Product Development';
 insert lrec;
        return lrec;
    }
// Utility method to create a test EmailMessage
    public static Messaging.SingleEmailMessage createTestEmail(String toAddress, String ccAddress, Id templateId, Id targetObjId) {
        Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
        email.setToAddresses(new String[] { toAddress });
        email.setCcAddresses(new String[] { ccAddress });
        email.setTemplateId(templateId);
        email.setTargetObjectId(targetObjId);
        return email;
    }
  // This Method to create a sample Error_Log__c record
    public static Error_Log__c createSampleErrorLog() {
        Error_Log__c error = new Error_Log__c();
        error.ErrorMessage__c = 'Error';
        error.ClassName__c = 'TestClass';
        error.MethodName__c = 'Testmethod';
        return error;
    }
  // This Method to create a list of Error_Log__c records
    public static List<Error_Log__c> createSampleErrorLogList(Integer numRecords) {
        List<Error_Log__c> errList = new List<Error_Log__c>();
        for (Integer i = 0; i < numRecords; i++) {
            Error_Log__c error = new Error_Log__c();
            error.ErrorMessage__c = 'Error ' + i;
            error.ClassName__c = 'TestClass ' + i;
            error.MethodName__c = 'Testmethod ' + i;
            errList.add(error);
        }
        return errList;
 }
}