/**
 * [NEW - Configure Quote] Send Quote To Customer action (30-Oct-2026).
 * Emails the Price Quotation PDF from Salesforce to the customer and the sales representative
 * (Account owner), with the LOB approvers (Approver 1/2/3) in CC, and sets the quote status to
 * "Presented to Customer". Manual only - the quote is never sent to the customer automatically on
 * approval. Uses the Quote_to_Customer Visualforce email template (the PDF is attached by the template).
 */
public without sharing class QuoteSendToCustomerController {

    @TestVisible private static final String STATUS_APPROVED  = 'Costing Pricing Approved';
    @TestVisible private static final String STATUS_PRESENTED = 'Presented to Customer';
    private static final String TEMPLATE_DEV_NAME = 'Quote_to_Customer';

    public class Recipient {
        @AuraEnabled public String role  { get; set; }
        @AuraEnabled public String name  { get; set; }
        @AuraEnabled public String email { get; set; }
        public Recipient(String role, String name, String email) {
            this.role = role; this.name = name; this.email = email;
        }
    }

    public class SendInfo {
        @AuraEnabled public String quoteName    { get; set; }
        @AuraEnabled public String quoteNumber  { get; set; }
        @AuraEnabled public String status       { get; set; }
        @AuraEnabled public String fromAddress  { get; set; }
        @AuraEnabled public String subject      { get; set; }
        @AuraEnabled public Boolean canSend     { get; set; }
        @AuraEnabled public String blockReason  { get; set; }
        @AuraEnabled public List<Recipient> toList { get; set; }
        @AuraEnabled public List<Recipient> ccList { get; set; }
        public SendInfo() {
            this.toList = new List<Recipient>();
            this.ccList = new List<Recipient>();
        }
    }

    private static Quote load(Id quoteId) {
        if (quoteId == null) {
            throw new AuraHandledException('No quote was provided.');
        }
        List<Quote> qs = [
            SELECT Id, Name, QuoteNumber, Status,
                   Account.Name, Account.Customer_EmailId__c,
                   Account.Owner.Name, Account.Owner.Email,
                   Contact.Name, Contact.Email,
                   LOB_Approver_1__r.Name, LOB_Approver_1__r.Email,
                   LOB_Approver_2__r.Name, LOB_Approver_2__r.Email,
                   LOB_Approver_3__r.Name, LOB_Approver_3__r.Email,
                   CC_Email__c
            FROM Quote WHERE Id = :quoteId
        ];
        if (qs.isEmpty()) {
            throw new AuraHandledException('Quote not found, or you do not have access to it.');
        }
        return qs[0];
    }

    /** Recipients and whether the quote may be sent (shown in the action before sending). */
    @AuraEnabled(cacheable=false)
    public static SendInfo getRecipients(Id quoteId) {
        Quote q = load(quoteId);
        SendInfo info = new SendInfo();
        info.quoteName   = q.Name;
        info.quoteNumber = q.QuoteNumber;
        info.status      = q.Status;
        info.subject     = 'Price Quotation ' + q.QuoteNumber + ' - ' + q.Name;
        // The email is sent as the running user unless an org-wide address is configured in Setup.
        info.fromAddress = UserInfo.getUserEmail();
        for (OrgWideEmailAddress owa : [SELECT Address FROM OrgWideEmailAddress WHERE IsAllowAllProfiles = true ORDER BY DisplayName LIMIT 1]) {
            info.fromAddress = owa.Address;
        }

        String custEmail = q.Account != null && String.isNotBlank(q.Account.Customer_EmailId__c)
            ? q.Account.Customer_EmailId__c
            : (q.Contact != null ? q.Contact.Email : null);
        String custName  = q.Contact != null && String.isNotBlank(q.Contact.Name)
            ? q.Contact.Name : (q.Account != null ? q.Account.Name : 'Customer');
        if (String.isNotBlank(custEmail)) {
            info.toList.add(new Recipient('Customer', custName, custEmail));
        }
        if (q.Account != null && q.Account.Owner != null && String.isNotBlank(q.Account.Owner.Email)) {
            info.toList.add(new Recipient('Sales Representative', q.Account.Owner.Name, q.Account.Owner.Email));
        }
        addApprover(info, 'LOB Approver 1', q.LOB_Approver_1__r);
        addApprover(info, 'LOB Approver 2', q.LOB_Approver_2__r);
        addApprover(info, 'LOB Approver 3', q.LOB_Approver_3__r);
        // Additional CC email(s) stored on the quote (comma / semicolon separated)
        if (String.isNotBlank(q.CC_Email__c)) {
            for (String e : q.CC_Email__c.split('[,;]')) {
                String addr = e.trim();
                if (addr.contains('@')) {
                    info.ccList.add(new Recipient('Additional CC', addr, addr));
                }
            }
        }

        if (q.Status != STATUS_APPROVED) {
            info.canSend = false;
            info.blockReason = 'The quote can be sent to the customer only after it is approved (status "'
                + STATUS_APPROVED + '"). Current status: ' + q.Status + '.';
        } else if (String.isBlank(custEmail)) {
            info.canSend = false;
            info.blockReason = 'No customer email found. Set Customer Email on the Account (or a Contact email on the quote) and try again.';
        } else {
            info.canSend = true;
        }
        return info;
    }

    /** HTML of the email body that will be sent (the Quote to Customer template), for the preview. */
    @AuraEnabled(cacheable=false)
    public static String getEmailPreview(Id quoteId) {
        if (quoteId == null) {
            throw new AuraHandledException('No quote was provided.');
        }
        PageReference pr = Page.QuoteCustomerEmailPreview;
        pr.getParameters().put('id', quoteId);
        try {
            return Test.isRunningTest() ? '<div>Email preview</div>' : pr.getContent().toString();
        } catch (Exception e) {
            throw new AuraHandledException('The email preview could not be built: ' + e.getMessage());
        }
    }

    private static void addApprover(SendInfo info, String role, User u) {
        if (u != null && String.isNotBlank(u.Email)) {
            info.ccList.add(new Recipient(role, u.Name, u.Email));
        }
    }

    /** Sends the quote PDF to the customer + rep (CC the LOB approvers) and sets status to Presented to Customer. */
    @AuraEnabled
    public static String sendQuote(Id quoteId) {
        SendInfo info = getRecipients(quoteId);
        if (!info.canSend) {
            throw new AuraHandledException(info.blockReason);
        }
        // 1) send the email (template render + delivery). Any failure here means nothing was sent.
        Integer[] counts;
        try {
            counts = sendEmail(quoteId, info);
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException('The quote could not be emailed: ' + e.getMessage()
                + ' The status was not changed.');
        }

        // 2) move the status. The email already went out, so a failure here is reported as such
        //    (status automation on this quote can raise its own errors) and the rep updates it manually.
        try {
            update new Quote(Id = quoteId, Status = STATUS_PRESENTED);
        } catch (Exception e) {
            throw new AuraHandledException('The quote was emailed to the customer, but its status could not be set to "'
                + STATUS_PRESENTED + '": ' + e.getMessage() + ' Please set the status manually.');
        }

        return 'Quote sent to ' + counts[0] + ' recipient(s)'
            + (counts[1] == 0 ? '' : ' and ' + counts[1] + ' in copy')
            + '. Status set to "' + STATUS_PRESENTED + '".';
    }

    /** Builds and sends the templated email (PDF attached by the template). Returns [toCount, ccCount]. */
    @TestVisible
    private static Integer[] sendEmail(Id quoteId, SendInfo info) {
        Set<String> toAddr = new Set<String>();
        for (Recipient r : info.toList) { toAddr.add(r.email); }
        Set<String> ccAddr = new Set<String>();
        for (Recipient r : info.ccList) { if (!toAddr.contains(r.email)) { ccAddr.add(r.email); } }

        Id templateId;
        for (EmailTemplate t : [SELECT Id FROM EmailTemplate WHERE DeveloperName = :TEMPLATE_DEV_NAME LIMIT 1]) {
            templateId = t.Id;
        }
        if (templateId == null) {
            throw new AuraHandledException('Email template "' + TEMPLATE_DEV_NAME + '" was not found.');
        }

        Messaging.SingleEmailMessage msg = new Messaging.SingleEmailMessage();
        msg.setTemplateId(templateId);           // Quote_to_Customer - attaches the Price Quotation PDF
        msg.setWhatId(quoteId);                   // {!relatedTo} in the template
        msg.setTargetObjectId(UserInfo.getUserId()); // used only for merge; not a recipient
        msg.setTreatTargetObjectAsRecipient(false);
        msg.setSaveAsActivity(false);
        msg.setToAddresses(new List<String>(toAddr));
        if (!ccAddr.isEmpty()) {
            msg.setCcAddresses(new List<String>(ccAddr));
        }

        List<Messaging.SendEmailResult> results = Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ msg });
        if (results != null && !results.isEmpty() && !results[0].isSuccess()) {
            String err = results[0].getErrors().isEmpty() ? 'unknown error' : results[0].getErrors()[0].getMessage();
            throw new AuraHandledException('The email could not be sent: ' + err);
        }
        return new Integer[]{ toAddr.size(), ccAddr.size() };
    }
}