@isTest
public  class BirthdayWishesBatchTest {
    @testSetup
    static void testData(){
        
        Profile p = [SELECT Id FROM Profile WHERE Name='Standard User']; 
        Blob b = Crypto.GenerateAESKey(128);
        String h = EncodingUtil.ConvertTohex(b);
        String uid = h.SubString(0,8);
        User u = new User(Alias = uid, Email= uid + '@testdomain.com', 
                          EmailEncodingKey='UTF-8', LastName='Testing', LanguageLocaleKey='en_US', 
                          LocaleSidKey='en_US', ProfileId = p.Id, 
                          TimeZoneSidKey='America/New_York', UserName= uid + '@testdomain.com',Primary_LoB__c = 'Salesphere IT');      
        
        insert u;
        System.runAs(u){
            List<Contact> lstContacts = new List<Contact>();
            for(Integer i = 0; i < 5; i++){
                Contact c = new Contact(
                    FirstName = 'Test' + i,
                    LastName = 'Contact',
                    Birthdate = Date.today(),
                    Email = 'test' + i + '@contact.com'
                );
                lstContacts.add(c);
            }
            insert lstContacts;
        }
        
        EmailTemplate validEmailTemplate = new EmailTemplate();
        validEmailTemplate.isActive = false;
        validEmailTemplate.Name = 'name';
        validEmailTemplate.DeveloperName = 'unique_name_addSomethingSpecialHere';
        validEmailTemplate.TemplateType = 'text';
        validEmailTemplate.FolderId = UserInfo.getUserId();
        validEmailTemplate.Subject = 'Your Subject Here';
        validEmailTemplate.Body = '';
        insert validEmailTemplate;         
    }
    
    
    @isTest static void testSchedule() {
    // Ensure data is prepared
    List<Contact> updatedContacts = [SELECT Id, Name, Is_Birthday_Wishes_Sent__c, Birthdate, Email FROM Contact];
    System.assert(updatedContacts.size() > 0, 'Contacts should be available for testing');
    
    // Start test context
    Test.startTest();
    BirthdayWishesBatch schedulerJob = new BirthdayWishesBatch();
    String cronExpression = '0 0 0 * * ? *'; // Schedule for Jan 1, 2025
    String jobId = System.schedule('Test Schedule Job', cronExpression, schedulerJob);
    Test.stopTest();
    
    // Verify post-scheduling behavior
    List<Contact> processedContacts = [SELECT Id, Is_Birthday_Wishes_Sent__c FROM Contact WHERE Id = :updatedContacts[0].Id];
    System.assertEquals(false, processedContacts[0].Is_Birthday_Wishes_Sent__c, 'Contacts should not have birthday wishes sent in test');
        
    }
    @isTest static void exceptionTesting(){
        List<Contact> updatedContacts = [SELECT Id, Name,Is_Birthday_Wishes_Sent__c, Birthdate, Email FROM Contact];
        Test.startTest();
        ExceptionLogger.logError('Test','test','Test','test','errorMessage',true);
        Test.stopTest();
    }
    @isTest static void inactiveSchedulerTesting(){
        Email_Service__mdt data = Email_Service__mdt.getInstance('Cron_Expression');
        Test.startTest();
        InactiveLeadReminderScheduler schedulerJob = new InactiveLeadReminderScheduler();
        String cronExpresion = '0 0 0 * * ? *';
        String jobId = System.schedule('Test', cronExpresion, schedulerJob);
        InactiveLeadReminderScheduler.scheduleaDailyBatch();
        Test.stopTest();
    }
}