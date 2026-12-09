public with sharing class RequestDocumentsAction {

    @InvocableMethod(label='Request For Documents' description='Emails the Account customer email and primary contact requesting required documents, with the sender in CC.')
    public static List<String> sendRequestForDocumentsEmail(List<Id> accountIds) {
        List<String> results = new List<String>();
        List<Error_Log__c> errorList = new List<Error_Log__c>();

        Map<Id, Account> accountMap = new Map<Id, Account>([
            SELECT Id, Name, Customer_EmailId__c,
                (SELECT Id, FirstName, Email FROM Contacts WHERE Email != null ORDER BY CreatedDate ASC LIMIT 1)
            FROM Account
            WHERE Id IN :accountIds
        ]);

        Id templateId;
        List<EmailTemplate> templates = [SELECT Id FROM EmailTemplate WHERE DeveloperName = :Constant.REQUEST_FOR_DOCUMENTS LIMIT 1];
        if (!templates.isEmpty()) {
            templateId = templates[0].Id;
        }

        if (templateId == null) {
            results.add('Request For Documents email template was not found.');
            return results;
        }

        String senderEmail = UserInfo.getUserEmail();
        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();

        for (Id accId : accountIds) {
            Account acc = accountMap.get(accId);
            if (acc == null) {
                results.add('Account not found for Id ' + accId + '.');
                continue;
            }

            String customerEmail = acc.Customer_EmailId__c;
            Contact primaryContact = acc.Contacts.isEmpty() ? null : acc.Contacts[0];

            if (String.isBlank(customerEmail) && primaryContact == null) {
                results.add('No customer email or contact with an email address was found on ' + acc.Name + '.');
                continue;
            }

            // Determine To address: Customer_EmailId__c takes priority; fall back to Contact email
            String toAddress = String.isNotBlank(customerEmail) ? customerEmail : primaryContact.Email;
            // targetObjectId must be a Contact/Lead/User for template merge fields
            Id targetId = primaryContact != null ? primaryContact.Id : UserInfo.getUserId();

            Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
            email.setTemplateId(templateId);
            email.setTargetObjectId(targetId);
            email.setTreatTargetObjectAsRecipient(false);

            // Build To list: customer email + contact email (deduplicated)
            Set<String> toSet = new Set<String>();
            List<String> toAddresses = new List<String>();
            if (String.isNotBlank(customerEmail)) {
                toSet.add(customerEmail.toLowerCase().trim());
                toAddresses.add(customerEmail.trim());
            }
            if (primaryContact != null && String.isNotBlank(primaryContact.Email)
                    && !toSet.contains(primaryContact.Email.toLowerCase().trim())) {
                toAddresses.add(primaryContact.Email.trim());
            }
            email.setToAddresses(toAddresses);

            if (String.isNotBlank(senderEmail)) {
                email.setCcAddresses(new List<String>{ senderEmail });
            }
            email.setWhatId(acc.Id);
            emails.add(email);
        }

        if (!emails.isEmpty()) {
            List<Messaging.SendEmailResult> emailResults = Messaging.sendEmail(emails, false);
            for (Messaging.SendEmailResult result : emailResults) {
                if (result.isSuccess()) {
                    results.add('Document request email sent successfully.');
                } else {
                    for (Database.Error err : result.getErrors()) {
                        errorList.add(ExceptionLogger.logError(RequestDocumentsAction.class.getName(), 'sendRequestForDocumentsEmail', String.valueOf(err.getStatusCode()), '', err.getMessage(), true));
                        results.add('Failed to send document request email: ' + err.getMessage());
                    }
                }
            }
        }

        if (!errorList.isEmpty()) {
            ExceptionLogger.logErrorList(errorList);
        }

        return results;
    }
}