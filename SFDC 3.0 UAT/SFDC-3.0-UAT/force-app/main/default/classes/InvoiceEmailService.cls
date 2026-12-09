/**
 * Emails selected outstanding invoices (Dispatch__c) as a PDF statement to one Contact,
 * with optional CC addresses. Used by the invoiceEmailSender LWC (Branch Account button)
 * and, through the invocable wrapper, by the older Invoice_Email_To_Customer flow.
 * Email layout follows the "Quote to Customer" template (QuoteCustomerEmailBody).
 */
public with sharing class InvoiceEmailService {

    public class Request {
        @InvocableVariable(required=true) public String invoiceIds;
        @InvocableVariable(required=true) public String contactId;
        @InvocableVariable(required=true) public String accountId;
    }

    public class Response {
        @InvocableVariable public Boolean success;
        @InvocableVariable public String message;
    }

    @InvocableMethod(label='Email Invoices to Customer' description='Generates a PDF of the selected invoices and emails it to the chosen Contact. Sender display name and reply-to are set to the Account Owner.')
    public static List<Response> send(List<Request> reqs) {
        List<Response> out = new List<Response>();
        for (Request r : reqs) {
            out.add(sendInvoices(r.accountId, parseIds(r.invoiceIds), r.contactId, new List<String>(), new List<String>()));
        }
        return out;
    }

    /** Core send: To = contact (+ extra To emails), optional CC emails. Never throws; the result says what happened. */
    public static Response sendInvoices(Id accountId, List<Id> invIds, Id contactId, List<String> toEmails, List<String> ccEmails) {
        Response resp = new Response();
        resp.success = false;
        try {
            if (invIds == null || invIds.isEmpty()) {
                resp.message = 'No invoices selected.';
                return resp;
            }
            // Contact is optional: when given it gets the activity and the Last Emailed To stamp.
            Contact c;
            if (contactId != null) {
                c = [SELECT Id, Name, Email FROM Contact WHERE Id = :contactId LIMIT 1];
                if (String.isBlank(c.Email)) {
                    resp.message = 'Selected contact (' + c.Name + ') has no email address.';
                    return resp;
                }
            }
            String cEmail = c == null ? '' : c.Email;
            Account a = [SELECT Id, Name, Owner.Name, Owner.Email FROM Account WHERE Id = :accountId LIMIT 1];

            List<Dispatch__c> invs = [
                SELECT Id, Name, Invoice_No__c, Invoice_Date__c, INVOICE_DUE_DATE__c, INVOICE_AMOUNT__c,
                       Collected_Amount__c, Pending_Amount__c, Days_Overdue__c, CurrencyIsoCode,
                       SalesOrder__r.Opportunity__c, SalesOrder__r.Opportunity__r.Name
                FROM Dispatch__c WHERE Id IN :invIds ORDER BY INVOICE_DUE_DATE__c NULLS LAST
            ];
            if (invs.isEmpty()) {
                resp.message = 'No invoices selected.';
                return resp;
            }

            List<String> invNos = new List<String>();
            Set<Id> oppIds = new Set<Id>();
            String oppName;
            for (Dispatch__c d : invs) {
                invNos.add(invoiceNo(d));
                oppIds.add(d.SalesOrder__r?.Opportunity__c);
                oppName = d.SalesOrder__r?.Opportunity__r?.Name;
            }
            // Link the email to the Opportunity only when every invoice belongs to the same one; otherwise to the Account.
            Boolean singleOpp = oppIds.size() == 1 && !oppIds.contains(null);
            Id whatId = singleOpp ? new List<Id>(oppIds)[0] : a.Id;
            String sender = (a.Owner != null && String.isNotBlank(a.Owner.Name)) ? a.Owner.Name : UserInfo.getName();

            Blob pdfBlob;
            if (Test.isRunningTest()) {
                pdfBlob = Blob.valueOf('TEST_PDF_CONTENT');
            } else {
                PageReference pdfPage = Page.InvoiceEmailPdf;
                pdfPage.getParameters().put('ids', String.join(invIds, ','));
                pdfBlob = pdfPage.getContentAsPDF();
            }
            Messaging.EmailFileAttachment attach = new Messaging.EmailFileAttachment();
            attach.setFileName(a.Name + ' - Invoice Statement ' + Datetime.now().format('dd-MMM-yyyy') + '.pdf');
            attach.setContentType('application/pdf');
            attach.setBody(pdfBlob);

            Messaging.SingleEmailMessage msg = new Messaging.SingleEmailMessage();
            if (c != null) {
                msg.setTargetObjectId(c.Id);
                msg.setTreatTargetObjectAsRecipient(true);
                msg.setWhatId(whatId);
                msg.setSaveAsActivity(true);
            } else {
                msg.setSaveAsActivity(false); // activity needs a Contact target
            }
            // Each address once: extra To without the contact's own email, CC without anything already in To.
            List<String> toExtra = new List<String>();
            for (String e : toEmails == null ? new List<String>() : toEmails) {
                if (!e.equalsIgnoreCase(cEmail) && !toExtra.contains(e)) toExtra.add(e);
            }
            List<String> cc = new List<String>();
            for (String e : ccEmails == null ? new List<String>() : ccEmails) {
                if (!e.equalsIgnoreCase(cEmail) && !toExtra.contains(e) && !cc.contains(e)) cc.add(e);
            }
            if (c == null && toExtra.isEmpty()) {
                resp.message = 'Add at least one To email.';
                return resp;
            }
            if (!toExtra.isEmpty()) msg.setToAddresses(toExtra);
            if (!cc.isEmpty()) msg.setCcAddresses(cc);
            // Task subject is 255 chars max; abbreviate so the activity keeps the invoice numbers.
            msg.setSubject(('Invoice ' + String.join(invNos, ', ') + ' - ' + a.Name).abbreviate(255));
            msg.setHtmlBody(emailHtml(c == null ? 'Sir/Madam' : c.Name, a.Name, singleOpp ? oppName : null, invs, sender));
            msg.setFileAttachments(new List<Messaging.EmailFileAttachment>{ attach });
            msg.setSenderDisplayName(sender);
            if (a.Owner != null && String.isNotBlank(a.Owner.Email)) {
                msg.setReplyTo(a.Owner.Email);
            }

            Messaging.SendEmailResult[] results = Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ msg });
            if (!results[0].isSuccess()) {
                resp.message = results[0].getErrors()[0].getMessage();
                return resp;
            }
            resp.success = true;
            List<String> allTo = new List<String>();
            if (c != null) allTo.add(c.Email);
            allTo.addAll(toExtra);
            resp.message = 'Email sent to ' + String.join(allTo, ', ')
                + (cc.isEmpty() ? '' : ' (cc ' + String.join(cc, ', ') + ')') + '.';

            // Stamp who/when on each invoice. Email is already sent, so a failed stamp only adds a note.
            Datetime now = Datetime.now();
            for (Dispatch__c d : invs) {
                d.Last_Emailed_To__c = c?.Id;
                d.Last_Emailed_On__c = now;
            }
            for (Database.SaveResult sr : Database.update(invs, false)) {
                if (!sr.isSuccess()) {
                    resp.message += ' (Could not record the send on invoice: ' + sr.getErrors()[0].getMessage() + ')';
                    break;
                }
            }
        } catch (Exception e) {
            resp.success = false;
            resp.message = 'Error: ' + e.getMessage();
        }
        return resp;
    }

    public static String invoiceNo(Dispatch__c d) {
        return String.isNotBlank(d.Invoice_No__c) ? d.Invoice_No__c : d.Name;
    }

    // ------------------------------------------------------------ email body (Quote to Customer look)

    private static final String TD_LABEL = 'padding:6px 10px;border:1px solid #e3e8ef;background:#f7f9fc;color:#5b6b7d';
    private static final String TD_VAL = 'padding:6px 10px;border:1px solid #e3e8ef';
    private static final String TD = 'padding:6px 8px;border:1px solid #e3e8ef';
    private static final String TD_NUM = 'padding:6px 8px;border:1px solid #e3e8ef;text-align:right';
    private static final String H = 'font-size:12px;font-weight:bold;color:#0b3a6e;letter-spacing:0.5px;margin-bottom:6px';

    @TestVisible
    private static String emailHtml(String contactName, String accountName, String oppName,
                                    List<Dispatch__c> invs, String sender) {
        Decimal amt = 0, col = 0, pen = 0;
        String cur = invs[0].CurrencyIsoCode;
        String rows = '';
        Integer n = 0;
        for (Dispatch__c d : invs) {
            n++;
            amt += nz(d.INVOICE_AMOUNT__c);
            col += nz(d.Collected_Amount__c);
            pen += nz(d.Pending_Amount__c);
            rows += '<tr><td style="' + TD + '">' + n + '</td>'
                  + '<td style="' + TD + '">' + esc(invoiceNo(d)) + '</td>'
                  + '<td style="' + TD + '">' + fmtDate(d.Invoice_Date__c) + '</td>'
                  + '<td style="' + TD + '">' + fmtDate(d.INVOICE_DUE_DATE__c) + '</td>'
                  + '<td style="' + TD_NUM + '">' + money(d.INVOICE_AMOUNT__c) + '</td>'
                  + '<td style="' + TD_NUM + '">' + money(d.Pending_Amount__c) + '</td>'
                  + '<td style="' + TD_NUM + '">' + (nz(d.Days_Overdue__c) > 0 ? String.valueOf(d.Days_Overdue__c.intValue()) : '-') + '</td></tr>';
        }
        String head = '<tr style="background:#f7f9fc;color:#5b6b7d">'
            + '<td style="' + TD + '">#</td><td style="' + TD + '">Invoice No</td><td style="' + TD + '">Invoice date</td>'
            + '<td style="' + TD + '">Due date</td><td style="' + TD_NUM + '">Amount</td><td style="' + TD_NUM + '">Pending</td>'
            + '<td style="' + TD_NUM + '">Days overdue</td></tr>';

        return '<table cellpadding="0" cellspacing="0" border="0" width="100%" style="background:#f4f6f9;padding:16px 0;font-family:Arial,Helvetica,sans-serif;color:#1f2a37;font-size:13px"><tr><td align="center">'
            + '<table cellpadding="0" cellspacing="0" border="0" width="680" style="background:#ffffff;border:1px solid #dde3ea">'
            + '<tr><td style="padding:18px 22px;border-bottom:3px solid #0176d3">'
            +   '<div style="font-size:11px;letter-spacing:1px;color:#5b6b7d;font-weight:bold">INVOICE STATEMENT</div>'
            +   '<div style="font-size:19px;font-weight:bold;color:#0b3a6e;margin-top:4px">' + esc(oppName == null ? accountName : oppName) + '</div>'
            +   '<div style="font-size:12.5px;color:#5b6b7d;margin-top:3px">' + esc(accountName) + ' &middot; ' + invs.size() + ' invoice(s)</div>'
            + '</td></tr>'
            + '<tr><td style="padding:16px 22px 4px;font-size:13px;line-height:20px">'
            +   'Dear ' + esc(contactName) + ',<br/><br/>'
            +   'Please find attached the statement of outstanding invoices for your account. A summary is given below for your reference.'
            + '</td></tr>'
            + '<tr><td style="padding:14px 22px 4px"><div style="' + H + '">STATEMENT SUMMARY</div>'
            +   '<table cellpadding="0" cellspacing="0" border="0" width="100%" style="border-collapse:collapse;font-size:12.5px">'
            +   '<tr><td width="34%" style="' + TD_LABEL + '">Currency</td><td style="' + TD_VAL + '">' + esc(cur) + '</td></tr>'
            +   '<tr><td style="' + TD_LABEL + '">Opportunity</td><td style="' + TD_VAL + '">' + esc(oppName == null ? '-' : oppName) + '</td></tr>'
            +   '<tr><td style="' + TD_LABEL + '">Number of invoices</td><td style="' + TD_VAL + '">' + invs.size() + '</td></tr>'
            +   '<tr><td style="' + TD_LABEL + '">Statement date</td><td style="' + TD_VAL + '">' + fmtDate(Date.today()) + '</td></tr>'
            +   '</table></td></tr>'
            + '<tr><td style="padding:14px 22px 4px"><div style="' + H + '">OUTSTANDING INVOICES</div>'
            +   '<table cellpadding="0" cellspacing="0" border="0" width="100%" style="border-collapse:collapse;font-size:12px">' + head + rows + '</table>'
            + '</td></tr>'
            + '<tr><td style="padding:14px 22px 4px"><table cellpadding="0" cellspacing="0" border="0" width="100%" style="border-collapse:collapse;font-size:12.5px">'
            +   '<tr><td style="padding:5px 10px;border:1px solid #e3e8ef;color:#5b6b7d">Total invoice amount</td><td style="padding:5px 10px;border:1px solid #e3e8ef;text-align:right">' + money(amt) + '</td></tr>'
            +   '<tr><td style="padding:5px 10px;border:1px solid #e3e8ef;color:#5b6b7d">Total received</td><td style="padding:5px 10px;border:1px solid #e3e8ef;text-align:right">' + money(col) + '</td></tr>'
            +   '<tr><td style="padding:7px 10px;border:1px solid #e3e8ef;font-weight:bold">Total outstanding</td><td style="padding:7px 10px;border:1px solid #e3e8ef;text-align:right;font-weight:bold;color:#0b3a6e">' + esc(cur) + ' ' + money(pen) + '</td></tr>'
            + '</table></td></tr>'
            + '<tr><td style="padding:16px 22px 20px;font-size:13px;line-height:20px">'
            +   'We request you to kindly arrange the payment of the outstanding amount at the earliest. If the payment has already been made, please share the remittance details so that we may update our records. For any query, please reply to this email.<br/><br/>'
            +   'Kind regards,<br/>' + esc(sender)
            + '</td></tr></table></td></tr></table>';
    }

    private static Decimal nz(Decimal d) { return d == null ? 0 : d; }
    private static String esc(Object v) { return v == null ? '' : String.valueOf(v).escapeHtml4(); }
    private static String fmtDate(Date d) {
        return d == null ? '-' : Datetime.newInstance(d, Time.newInstance(0, 0, 0, 0)).format('dd-MMM-yyyy');
    }
    private static String money(Decimal d) {
        Decimal v = nz(d).setScale(2);
        // Grouped thousands (e.g. 24,004.00); format() alone drops trailing zeros.
        String s = v.format();
        if (!s.contains('.')) s += '.00';
        else if (s.substringAfter('.').length() == 1) s += '0';
        return s;
    }

    private static List<Id> parseIds(String raw) {
        List<Id> out = new List<Id>();
        if (String.isBlank(raw)) return out;
        for (String part : raw.replace(',', ';').split(';')) {
            String s = part.trim();
            if (String.isBlank(s)) continue;
            try { out.add((Id) s); } catch (Exception e) { /* skip bad */ }
        }
        return out;
    }
}