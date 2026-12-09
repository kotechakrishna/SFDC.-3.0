/**
 * DispatchEmailHelper
 * Runs the Sample Request dispatch-email lookup and send WITHOUT SHARING so the
 * Sample Manager user (who does not have Contact read access) can still trigger
 * an email to the Contact. Only invoked by SampleRequestController.saveDispatchDetails.
 */
public without sharing class DispatchEmailHelper {

    public static List<Sample_Request__c> loadRequest(Id recordId) {
        return [
            SELECT Name, Product__r.Name, Quantity__c, Plant__c, Material_Number__c,
                   Tracking_Link__c, Tracking_Number__c, Courier_Service_Provider__c,
                   Dispatch_Due_Date__c,
                   Street_House_Number__c, Street_2__c, Street_3__c,
                   City__c, Postal_Code__c, Region__c, Country__c,
                   Contact__c, Contact__r.Name, Contact__r.Email,
                   Account__r.Owner.Name, Account__r.Owner.Email
            FROM Sample_Request__c
            WHERE Id = :recordId
            LIMIT 1
        ];
    }

    public static Messaging.SendEmailResult[] send(Messaging.SingleEmailMessage mail) {
        return Messaging.sendEmail(new Messaging.SingleEmailMessage[]{ mail }, false);
    }

    /**
     * Sends the stored template for the Sample Request to one address. Sender display name and
     * reply-to are the account owner (customer-facing mail: no Org-Wide Email Address). The
     * recipient is the To address only; nothing is saved as an activity.
     */
    public static Messaging.SendEmailResult[] sendTemplated(
        String templateDeveloperName, Id recordId, String toEmail, String senderDisplayName, String replyTo
    ) {
        return EmailServiceController.sendTemplated(
            templateDeveloperName, recordId, new List<String>{ toEmail }, null, senderDisplayName, replyTo
        );
    }
}