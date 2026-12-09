global class DocumentExpiryNotifierScheduler implements Schedulable {
    global void execute(SchedulableContext sc) {
        // Query accounts that have an expiry date 30 days from now
        Date expiryDate = Date.today().addDays(30);
        List<Account> accountsToNotify = [
            SELECT Id, Name, Owner.Email, Owner.FirstName, Document_Expiry_Date__c 
            FROM Account
            WHERE Document_Expiry_Date__c = :expiryDate
        ];
        
        // Prepare email notifications using the email template
        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();
        
        // call email template
        Id templateId = [SELECT Id FROM EmailTemplate WHERE DeveloperName = 'Tax_Document_Expiry_Approaching' LIMIT 1].Id;

        for (Account acc : accountsToNotify) {
            Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
            email.setTemplateId(templateId);
            email.setTargetObjectId(acc.OwnerId);
            email.setSaveAsActivity(false); // Prevent the email from being logged in activity history
            
            // Set additional variables for merge fields if needed
            email.setWhatId(acc.Id); // This links the email to the specific Account record
            
            // Add any specific merge fields that your template requires
            //email.setToAddresses(new String[] { acc.Owner.Email });
             email.setToAddresses(new String[] { 'Yogesh.Kantak@pgpfirst.com' });
            
            emails.add(email);
        }

        // Send emails
        if (!emails.isEmpty() && !Test.isRunningTest()) {
            Messaging.sendEmail(emails);
        }

    }
}