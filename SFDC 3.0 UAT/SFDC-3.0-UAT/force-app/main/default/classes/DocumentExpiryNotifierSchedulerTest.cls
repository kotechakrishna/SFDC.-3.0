@isTest
public class DocumentExpiryNotifierSchedulerTest {

    @testSetup
    static void testData(){
        EmailTemplate validEmailTemplate = new EmailTemplate();
        validEmailTemplate.isActive = false;
        validEmailTemplate.Name = 'name';
        validEmailTemplate.DeveloperName = 'Tax_Document_Expiry_Approaching';
        validEmailTemplate.TemplateType = 'text';
        validEmailTemplate.FolderId = UserInfo.getUserId();
        validEmailTemplate.Subject = 'Your Subject Here';
        validEmailTemplate.Body = '';
        validEmailTemplate.isActive = true;
        insert validEmailTemplate;         
    }
    @isTest static void testSchedule() {
        // Create test Accounts
        Account acc1 = new Account(Name = 'Test Account 1',Document_Expiry_Date__c=Date.today().addDays(30), AccountNumber = 'CUST001',Country__c = 'India', Region__c = 'Goa');
        Account acc2 = new Account(Name = 'Test Account 2',Document_Expiry_Date__c=Date.today().addDays(30), AccountNumber = 'CUST002',Country__c = 'India', Region__c = 'Goa');
        insert new List<Account>{acc1, acc2};
        
            
        Test.startTest();
        DocumentExpiryNotifierScheduler schedulerJob = new DocumentExpiryNotifierScheduler();
        String cronExpression = '0 0 0 * * ? *'; // Schedule for Jan 1, 2025
        String jobId = System.schedule('Test Schedule Job', cronExpression, schedulerJob);
        Test.stopTest();
    }
}