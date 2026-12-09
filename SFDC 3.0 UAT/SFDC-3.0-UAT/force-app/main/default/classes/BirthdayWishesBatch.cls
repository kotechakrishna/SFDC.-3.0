public  class BirthdayWishesBatch implements Database.Batchable<SObject>, Database.Stateful,Schedulable{
    
    private  Id emailTemplateId;

    public BirthdayWishesBatch() {
        getEmailTemplates();
    }

    public Database.QueryLocator start(Database.BatchableContext BC) {
        
        Integer dayInMonth = Date.today().day();
        Integer month = Date.today().month();
       
        String query ='SELECT id , Name,Owner.Email,Is_Birthday_Wishes_Sent__c, Birthdate, '+
        ' Email from Contact WHERE CALENDAR_MONTH(Birthdate)  =: month '+
        ' AND DAY_IN_MONTH(Birthdate) =: dayInMonth '+
        ' AND Contact_Status__c =\'Active\' AND HasOptedOutOfEmail= false';
        return Database.getQueryLocator(query);  
    }

    public void execute(Database.BatchableContext BC, List<Contact> scope) {
        sendEmails(scope);
    }

    public void finish(Database.BatchableContext BC) {

    }

    public void sendEmails(List<Contact> listOfContact){
        Map<Id, Contact> contactMap= new Map<Id, Contact>();
        List<Messaging.SingleEmailMessage> emailList= new  List<Messaging.SingleEmailMessage>(); 
        for(Contact contact : listOfContact){
            emailList.add(EmailServiceController.sendEmail(emailTemplateId, contact.Id, contact.Email, contact.Owner.Email));
        }
        if(!emailList.isEmpty()){
           List<Messaging.SendEmailResult> emailresults = Messaging.sendEmail(emailList,false);
           List<Error_Log__c> errorList = new List<Error_Log__c>();
           for(Messaging.SendEmailResult er:emailresults){
            if(!er.isSuccess()){ 
                     for(Database.Error err : er.getErrors()) {
                       errorList.add(ExceptionLogger.logError(BirthdayWishesBatch.class.getName(),'sendEmails',String.valueOf(err.getStatusCode()),'',err.getMessage(),true));
                    }
            }   
        }
         if(!errorList.isEmpty()){
                ExceptionLogger.logErrorList(errorList);
        }
    }
}

    public  void getEmailTemplates(){
        List<EmailTemplate> emailTemplateList = [SELECT Id, DeveloperName FROM EmailTemplate WHERE DeveloperName =: Constant.BIRTHDAY_WISH];
        if(!emailTemplateList.isEmpty()){
            emailTemplateId = emailTemplateList[0].Id;
        }
    }

    public void  execute(SchedulableContext sc){
        BirthdayWishesBatch birthdayWishesBatch = new BirthdayWishesBatch();
        Database.executeBatch(birthdayWishesBatch);
    }
}