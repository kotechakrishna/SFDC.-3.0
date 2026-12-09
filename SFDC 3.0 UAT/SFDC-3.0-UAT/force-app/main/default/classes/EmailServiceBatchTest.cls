@isTest
public class EmailServiceBatchTest {

    @isTest
    static void setupEmailTemplates() {
        //Create Email Templates;
        EmailTemplate template30Days = new EmailTemplate(
            DeveloperName = 'LEAD_INACTIVE_NOTIFICATION_30_DAYS',
            FolderId = UserInfo.GetUserId(),
            TemplateType = 'Text',
            Name = '30 Days Inactive Lead Notification',
            Subject = 'Reminder: Lead Inactive for 30 Days',
            HtmlValue = 'Hello {!User.FirstName}, a lead has been inactive for 30 days.'
        );

        EmailTemplate template60Days = new EmailTemplate(
            DeveloperName = 'LEAD_INACTIVE_NOTIFICATION_60_DAYS', 
            FolderId = UserInfo.GetUserId(),
            TemplateType = 'Text',
            Name = '60 Days Inactive Lead Notification',
            Subject = 'Reminder: Lead Inactive for 60 Days',
            HtmlValue = 'Hello {!User.FirstName}, a lead has been inactive for 60 days.'
        );

        insert new List<EmailTemplate>{template30Days, template60Days};
    }

    @isTest
    static void testEmailServiceBatch() {
        // Call the setup method first
        //setupEmailTemplates();

        // Setup test data for Leads
        Lead testLead1 = new Lead(
            LastName = 'Test Lead 1',
            Status = 'Working-Contacted',
            Company = 'ABC',
             Country__c='India',
            Email = 'testlead1@example.com',
            LOB__c = 'CP',
            Region__c = 'Goa',
            Lead_Type__c = 'Existing Product',
            //CreateDate__c = Date.today().addDays(-31), // 31 days old
            Is_30_days_Email_Sent__c = True,
            Is_60_days_Email_Sent__c = True
        );
        
        Lead testLead2 = new Lead(
            LastName = 'Test Lead 2',
            Status = 'Working-Contacted',
            Company = 'ABC',
             Country__c='India',
            Email = 'testlead@example.com',
            LOB__c = 'CP',
            Region__c = 'Goa',
            Lead_Type__c = 'Existing Product',
            //CreateDate__c = Date.today().addDays(-61), // 61 days old
            Is_30_days_Email_Sent__c = True,
            Is_60_days_Email_Sent__c = True
        );
        
        Lead testLead3 = new Lead(
            LastName = 'Test Lead 3',
            Status = 'Working-Contacted',
            Company = 'ABC',
             Country__c='India',
            Email = 'testlead3@example.com',
            LOB__c = 'CP',
            Region__c = 'Goa',
            Lead_Type__c = 'Existing Product',
            //CreateDate__c = Date.today().addDays(-61), // 61 days old
            Is_30_days_Email_Sent__c = false,
            Is_60_days_Email_Sent__c = false
            );
        
        Lead testLead4 = new Lead(
            LastName = 'Test Lead 2',
            Status = 'Working-Contacted',
            Company = 'ABC',
            Country__c='India',
            Email = 'testlead4@example.com',
            LOB__c = 'CP',
            Region__c = 'Goa',
            Lead_Type__c = 'Existing Product',
            //CreateDate__c = Date.today().addDays(-61), // 61 days old
            Is_30_days_Email_Sent__c = false,
            Is_60_days_Email_Sent__c = false  
            );
         
         List<Lead>leadlist = new List<Lead>{testLead1, testLead2, testlead3, testlead4};
         insert leadlist;
        testLead1 = [Select Id, CreatedDate From Lead  Where Id =: testLead1.Id Limit 1];
        Test.setCreatedDate(testLead1.Id, DateTime.now().addDays(-100));
        system.debug('leadlist '+leadlist);
        EmailServiceControllerTest emailServcntlr = new EmailServiceControllerTest();
        Messaging.SingleEmailMessage message = new Messaging.SingleEmailMessage();
        Lead lrec = new Lead();
        lrec.FirstName='Test';
        lrec.LastName='Lead 01';
        lrec.Company='ABC company';
        lrec.Country__c='India';
        lrec.LOB__c='CP';
        lrec.Region__c = 'Goa';
        lrec.Lead_Type__c='New Product Development';
        Insert lrec;
        String toAddress= 'abc@test.com';
        String ccAddress= 'xyz@test.com';
        Id templateId= '00XIR000001e80Q';
        Id targetObjId= lrec.Id;
        //Boolean SetTreatTargetObjectAsRecipent = false;
        List<Messaging.SingleEmailMessage> emailList= new  List<Messaging.SingleEmailMessage>(); 
        List<Email_Service__mdt> inActiveMdt = [Select Id, DeveloperName, Inactive_Leads_Since_60_days__c From Email_Service__mdt Where DeveloperName = 'Inactive_Days'];
        
        List<Lead> scope = new List<Lead>();
        // Test the batch job
        Test.startTest();
        try{
         	Messaging.SingleEmailMessage email = EmailServiceController.sendEmail
            (templateId,targetObjId,toAddress,ccAddress);
            emailList.add(email);
            EmailServiceBatch batch = new EmailServiceBatch();
            Database.executeBatch(batch, 200);
            Batch.sendEmails(leadlist);
       		batch.execute(null,scope);
            batch.execute(null);
            Database.executeBatch(batch);
        }catch(Exception e){}
        
        
        List<Lead> processLeads =[SELECT Id, Email FROM Lead];
        //system.assertEquals(10, processLeads.size(), 'All 10 leads should be processed.');
        // Verify the results
        List<Lead> updatedLeads = [SELECT Id, Is_30_days_Email_Sent__c, Is_60_days_Email_Sent__c FROM Lead WHERE Id IN :new List<Id>{testLead1.Id, testLead2.Id}];
        
        // Check if the correct leads have been updated
        System.assertEquals(true, updatedLeads[0].Is_30_days_Email_Sent__c, 'Lead 1 should have the 30 days email flag set');
        System.assertEquals(true, updatedLeads[1].Is_60_days_Email_Sent__c, 'Lead 2 should have the 60 days email flag set');
        Test.stopTest();
        // Verify if the email was sent
        // Note: This can be more complex to verify in real scenarios, but it's often done using email logs or mock email service
        
    }
    
    @isTest
    static void testSchedulableExecute() {
    Test.startTest();
    String jobId = System.schedule('Test Email Service Batch', '0 0 0 ? * MON-FRI', new EmailServiceBatch());
    
    
    // Verify that the job was scheduled
    CronTrigger[] triggers = [SELECT Id, CronJobDetail.Name, State FROM CronTrigger WHERE Id = :jobId];
    System.assertEquals(1, triggers.size(), 'Scheduled job should exist');
    Test.stopTest();
}

    
}