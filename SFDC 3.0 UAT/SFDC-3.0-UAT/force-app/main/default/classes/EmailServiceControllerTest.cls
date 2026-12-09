@istest
public class EmailServiceControllerTest {
    public static testmethod void testEmailService(){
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
        
        Messaging.SingleEmailMessage email = EmailServiceController.sendEmail
            (templateId,targetObjId,toAddress,ccAddress);
    }
}