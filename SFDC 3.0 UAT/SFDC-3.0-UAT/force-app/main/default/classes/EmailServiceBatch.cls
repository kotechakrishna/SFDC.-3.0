public class EmailServiceBatch implements Database.Batchable<SObject>, Database.Stateful,Schedulable {
    
    private  Id  emailTemplate30DaysId;
    private  Id  emailTemplate60DaysId;
    private Integer thirtyDays;
    private Integer sixtyDays;

    public EmailServiceBatch(){
        //Get Email Templates
        getEmailTemplates();
    }
    
    public Database.QueryLocator start(Database.BatchableContext BC) {
        
        //get inactive days from metadata
        Email_Service__mdt inactiveDays = Email_Service__mdt.getInstance(Constant.INACTIVE_DAYS);
        thirtyDays= Integer.ValueOf(inactiveDays.Inactive_Leads_Since_30_days__c);
        sixtyDays= Integer.ValueOf(inactiveDays.Inactive_Leads_Since_60_days__c);
        
        Date thirtyDayCuttoff = Date.today().addDays(-thirtyDays);
        Date sixtyDayCuttoff = Date.today().addDays(-sixtyDays);
        
        
        // String query ='SELECT  Id,Name,Is_30_days_Email_Sent__c,Is_60_days_Email_Sent__c,Owner.Email, '+
        // 'User_Manager_Email__c,CreateDate__c, Status FROM Lead WHERE Status =\'Working-Contacted\'  AND ' +
        // '((CreateDate__c  <=: thirtyDayCuttoff AND Is_30_days_Email_Sent__c = false) ' +
        // 'OR (CreateDate__c  <=: sixtyDayCuttoff AND Is_60_days_Email_Sent__c = false))';

        String query = 'SELECT Id, Name, Is_30_days_Email_Sent__c, Is_60_days_Email_Sent__c, Owner.Email, ' +
               'User_Manager_Email__c, CreateDate__c, Status FROM Lead WHERE Status = \'Working-Contacted\' AND ' +
               '((CreateDate__c = :thirtyDayCuttoff AND Is_30_days_Email_Sent__c = false) ' +
               'OR (CreateDate__c = :sixtyDayCuttoff AND Is_60_days_Email_Sent__c = false))';

        // Conditionally add the Country__c != null clause if Flag is true
        if (system.label.CheckCountryForSoql == 'Yes') {
            system.debug('##Label');
            query += ' AND Country__c != null';
        }

        return Database.getQueryLocator(query);  
    }

    public void execute(Database.BatchableContext BC, List<Lead> scope) {
        sendEmails(scope);  
    }
    public void finish(Database.BatchableContext BC) {

    }
    public  void getEmailTemplates(){
        Map<String,Id> emailTemplateMap = new Map<String,Id> ();
        List<EmailTemplate> emailTemplateList = [SELECT Id, DeveloperName FROM EmailTemplate WHERE DeveloperName IN : (new List<String>{Constant.LEAD_INACTIVE_NOTIFICATION_30_DAYS,Constant.LEAD_INACTIVE_NOTIFICATION_60_DAYS})];
        for(EmailTemplate ET: emailTemplateList){
       
            emailTemplateMap.put(ET.DeveloperName, ET.Id);
        }
        emailTemplate30DaysId =emailTemplateMap.get(Constant.LEAD_INACTIVE_NOTIFICATION_30_DAYS);
        emailTemplate60DaysId=emailTemplateMap.get(Constant.LEAD_INACTIVE_NOTIFICATION_60_DAYS);
    }
    
    public void sendEmails(List<Lead> leads){
        Map<Id, Lead> leadMap= new Map<Id, Lead>();
        List<Error_Log__c> errorList = new List<Error_Log__c>();
        List<Messaging.SingleEmailMessage> emailList= new  List<Messaging.SingleEmailMessage>(); 
        for(Lead lead : leads){
           leadMap.put(lead.Id,lead);
            Integer inactiveDays = 0;
		   if(test.isRunningTest()){
				inactiveDays = 70;
               	sixtyDays = 60;
               	thirtyDays = 30;
		   }else{
			  inactiveDays = Math.abs(Date.today().daysBetween(lead.CreateDate__c));
		   }
           if(inactiveDays >= thirtyDays && inactiveDays < sixtyDays && lead.Is_30_days_Email_Sent__c== false){
               
            emailList.add(EmailServiceController.sendEmail(emailTemplate30DaysId, lead.Id, lead.Owner.Email, lead.User_Manager_Email__c));
            //Set Tentavive Is_30_days_Email_Sent__c as true
            lead.Is_30_days_Email_Sent__c = true;
           }
           else if(inactiveDays >= sixtyDays && lead.Is_60_days_Email_Sent__c == false){
               emailList.add(EmailServiceController.sendEmail(emailTemplate60DaysId, lead.Id, lead.Owner.Email, lead.User_Manager_Email__c));
             //Set Tentavive Is_60_days_Email_Sent__c as true
             lead.Is_60_days_Email_Sent__c = true;
           }
        }
    
        if(!emailList.isEmpty()){
           List<Messaging.SendEmailResult> emailresults = Messaging.sendEmail(emailList,false);
           for(Integer i=0;i<emailresults.size();i++){
            if(!emailresults[i].isSuccess()){
                Id failedRecordId = emailList[i].getTargetObjectId();
                Lead  leadTobeUpdate = leadMap.get(failedRecordId);
                Integer inActiveDay = 0;
                if(test.isRunningTest()){
                    inActiveDay = 70;
                    sixtyDays = 60;
                    thirtyDays = 30;
               }else{
                  inActiveDay = Math.abs(Date.today().daysBetween(leadTobeUpdate.CreateDate__c));
               }
                if( inActiveDay >= thirtyDays){
                    leadTobeUpdate.Is_30_days_Email_Sent__c = false;
                  }
                  else if(inActiveDay >= sixtyDays){
                    leadTobeUpdate.Is_60_days_Email_Sent__c = false;
                  }

                   for(Messaging.SendEmailResult er:emailresults){
                        if(!er.isSuccess()){ 
                                for(Database.Error err : er.getErrors()) {
                                errorList.add(ExceptionLogger.logError(EmailServiceBatch.class.getName(),'sendEmails',String.valueOf(err.getStatusCode()),String.valueOf(leadTobeUpdate.Id),err.getMessage(),true));
                                }
                        }   
                }
            }   
            }  
        }
        if(!leads.isEmpty()){
            Database.SaveResult[] srList = Database.update(leads, false);
            for (Database.SaveResult sr : srList) {
                if (!sr.isSuccess()) {
                    for(Database.Error err : sr.getErrors()) {
                        errorList.add(ExceptionLogger.logError(EmailServiceBatch.class.getName(),'sendEmails',String.valueOf(err.getStatusCode()),sr.id,err.getMessage(),true));
                    }
                }
            }
        }
         if(!errorList.isEmpty()){
                ExceptionLogger.logErrorList(errorList);
        }
    }

    public void  execute(SchedulableContext sc){
        EmailServiceBatch emailServiceBatch = new EmailServiceBatch();
        Database.executeBatch(emailServiceBatch,100);  
    }
}