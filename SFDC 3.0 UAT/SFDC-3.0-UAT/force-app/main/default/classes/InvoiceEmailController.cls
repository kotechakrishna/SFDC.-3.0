/**
 * Backs the invoiceEmailSender LWC (Branch Account > Email Invoices to Customer).
 * Outstanding invoices (Dispatch__c, Pending > 0) of the Account, grouped by Opportunity
 * (Invoice -> Sales Order -> Opportunity). To = the Opportunity's Primary contact role;
 * invoices without an Opportunity fall back to a choice of the Account's contacts.
 */
public with sharing class InvoiceEmailController {

    public class Invoice {
        @AuraEnabled public Id id;
        @AuraEnabled public String invoiceNo;
        @AuraEnabled public Date invoiceDate;
        @AuraEnabled public Date dueDate;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public Decimal pending;
        @AuraEnabled public Decimal daysOverdue;
        @AuraEnabled public String currencyCode;
        @AuraEnabled public String lastEmailedTo;
        @AuraEnabled public Datetime lastEmailedOn;
    }

    public class Person {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String email;
        @AuraEnabled public String role;
        public Person(Id id, String name, String email, String role) {
            this.id = id; this.name = name; this.email = email; this.role = role;
        }
    }

    public class OppGroup {
        @AuraEnabled public String key;          // Opportunity Id, or 'none'
        @AuraEnabled public Id opportunityId;
        @AuraEnabled public String opportunityName;
        @AuraEnabled public Person primary;      // Opportunity Primary contact role (null when missing)
        @AuraEnabled public List<Person> others = new List<Person>();   // other contact roles, for info
        @AuraEnabled public List<Person> accountContacts = new List<Person>(); // no-Opportunity group only
        @AuraEnabled public List<Invoice> invoices = new List<Invoice>();
        @AuraEnabled public Decimal totalPending = 0;
        @AuraEnabled public List<Source> sources = new List<Source>(); // one editable To/CC box per source
    }

    /** One auto-fill source = one editable box on the screen (shown even when nothing was found). */
    public class Source {
        @AuraEnabled public String field;   // To / CC
        @AuraEnabled public String label;   // e.g. Account Owner
        @AuraEnabled public String value;   // the email(s) found, '' when none
        @AuraEnabled public String note;    // why it is empty / what was skipped
        public Source(String field, String label, String value, String note) {
            this.field = field; this.label = label; this.value = value; this.note = note;
        }
    }

    /** Tests only: replaces CSR_Contact__mdt.getAll() (CMDT rows cannot be inserted in tests). */
    @TestVisible
    private static Map<String, CSR_Contact__mdt> csrOverride;

    @TestVisible
    private static List<Source> recipients(Account branch, Opportunity opp, Person primary) {
        List<Source> r = new List<Source>();
        // To: Primary contact, then Customer EmailId of the Branch Account (or of the Opportunity's Account when blank).
        if (opp != null) {
            r.add(source('To', 'Primary contact', primary == null ? null : primary.email,
                primary == null ? 'No Primary contact role on the Opportunity' : 'Primary contact has no email'));
        }
        String cust = branch.Customer_EmailId__c;
        if (String.isBlank(cust) && opp != null && opp.Account != null) cust = opp.Account.Customer_EmailId__c;
        r.add(source('To', 'Customer EmailId', cust, 'Customer EmailId is empty on the Account'));

        // CC: CSR (CSR_Contact__mdt by name), Account Owner, Opportunity Owner.
        String csrCode = branch.CSR__c;
        if (String.isBlank(csrCode) && opp != null && opp.Account != null) csrCode = opp.Account.CSR__c;
        String csr = csrName(csrCode); // UAT stores a code (e.g. 4000070); the label is the person's name
        if (String.isBlank(csr)) {
            r.add(source('CC', 'CSR', null, 'No CSR on the Account'));
        } else {
            r.add(source('CC', 'CSR - ' + csr, csrEmail(csr),
                'No Email in CSR Contact metadata for ' + csr + ' - type it here'));
        }
        r.add(source('CC', 'Account Owner', (opp != null && opp.Account != null) ? opp.Account.Owner.Email : branch.Owner.Email, 'Account Owner has no email'));
        if (opp != null) r.add(source('CC', 'Opportunity Owner', opp.Owner.Email, 'Opportunity Owner has no email'));
        return r;
    }

    /** A box: the valid emails of raw; the note says why it is empty or which part was not an email. */
    private static Source source(String field, String label, String raw, String missing) {
        List<String> emails = new List<String>();
        addAll(emails, raw);
        List<String> bad = new List<String>();
        if (String.isNotBlank(raw)) {
            for (String part : raw.split('[,;\\s]+')) {
                if (String.isNotBlank(part) && !EMAIL.matcher(part.trim()).matches()) bad.add(part.trim());
            }
        }
        String note = String.isBlank(raw) ? missing : (bad.isEmpty() ? null : 'Skipped, not an email: ' + String.join(bad, ', '));
        return new Source(field, label, String.join(emails, ', '), note);
    }

    /** CSR email from CSR_Contact__mdt (CSR_Name__c, active), else an active User with that name. */
    @TestVisible
    private static String csrEmail(String csr) {
        String k = csr.trim().toLowerCase();
        if (!CSR_EMAIL.containsKey(k)) { // once per CSR name, not per group
            String email;
            for (CSR_Contact__mdt c : (csrOverride != null ? csrOverride : CSR_Contact__mdt.getAll()).values()) {
                if (c.Active__c && String.isNotBlank(c.Email__c) && c.CSR_Name__c?.trim().toLowerCase() == k) email = c.Email__c;
            }
            if (email == null) {
                List<User> u = [SELECT Email FROM User WHERE IsActive = true AND Name = :csr.trim() LIMIT 1];
                if (!u.isEmpty()) email = u[0].Email;
            }
            CSR_EMAIL.put(k, email);
        }
        return CSR_EMAIL.get(k);
    }

    private static final Map<String, String> CSR_EMAIL = new Map<String, String>();

    @TestVisible
    private static String csrName(String code) {
        if (String.isBlank(code)) return null;
        for (Schema.PicklistEntry pe : Account.CSR__c.getDescribe().getPicklistValues()) {
            if (pe.getValue() == code) return pe.getLabel();
        }
        return code;
    }
    private static final Pattern EMAIL =Pattern.compile('^[A-Za-z0-9._%+\'-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$');

    /** Adds the valid, not-yet-present emails from a text that may hold several (comma/semicolon/space). */
    private static void addAll(List<String> target, String raw) {
        if (String.isBlank(raw)) return;
        for (String part : raw.split('[,;\\s]+')) {
            String e = part.trim().toLowerCase();
            if (String.isNotBlank(e) && EMAIL.matcher(e).matches() && !target.contains(e)) target.add(e);
        }
    }

    private static Account branch(Id accountId) {
        return [SELECT Id, Customer_EmailId__c, CSR__c, Owner.Email FROM Account WHERE Id = :accountId];
    }

    private static Map<Id, Opportunity> opps(Set<Id> oppIds) {
        return new Map<Id, Opportunity>([
            SELECT Id, Owner.Email, Account.Customer_EmailId__c, Account.CSR__c, Account.Owner.Email
            FROM Opportunity WHERE Id IN :oppIds
        ]);
    }

    @AuraEnabled
    public static List<OppGroup> getGroups(Id accountId) {
        Map<String, OppGroup> groups = new Map<String, OppGroup>();
        for (Dispatch__c d : [
            SELECT Id, Name, Invoice_No__c, Invoice_Date__c, INVOICE_DUE_DATE__c, INVOICE_AMOUNT__c,
                   Pending_Amount__c, Days_Overdue__c, CurrencyIsoCode, Last_Emailed_On__c, Last_Emailed_To__r.Name,
                   SalesOrder__r.Opportunity__c, SalesOrder__r.Opportunity__r.Name
            FROM Dispatch__c
            WHERE SO_Account_Name__c = :accountId AND Pending_Amount__c > 0
            ORDER BY INVOICE_DUE_DATE__c NULLS LAST
            LIMIT 2000
        ]) {
            Id oppId = d.SalesOrder__r?.Opportunity__c;
            String key = oppId == null ? 'none' : String.valueOf(oppId);
            OppGroup g = groups.get(key);
            if (g == null) {
                g = new OppGroup();
                g.key = key;
                g.opportunityId = oppId;
                g.opportunityName = oppId == null ? 'No Opportunity' : d.SalesOrder__r.Opportunity__r.Name;
                groups.put(key, g);
            }
            Invoice i = new Invoice();
            i.id = d.Id;
            i.invoiceNo = InvoiceEmailService.invoiceNo(d);
            i.invoiceDate = d.Invoice_Date__c;
            i.dueDate = d.INVOICE_DUE_DATE__c;
            i.amount = d.INVOICE_AMOUNT__c;
            i.pending = d.Pending_Amount__c;
            i.daysOverdue = d.Days_Overdue__c;
            i.currencyCode = d.CurrencyIsoCode;
            i.lastEmailedTo = d.Last_Emailed_To__r?.Name;
            i.lastEmailedOn = d.Last_Emailed_On__c;
            g.invoices.add(i);
            g.totalPending += d.Pending_Amount__c == null ? 0 : d.Pending_Amount__c;
        }

        Set<Id> oppIds = new Set<Id>();
        for (OppGroup g : groups.values()) {
            if (g.opportunityId != null) oppIds.add(g.opportunityId);
        }
        if (!oppIds.isEmpty()) {
            for (OpportunityContactRole r : [
                SELECT OpportunityId, IsPrimary, Role, Contact.Id, Contact.Name, Contact.Email
                FROM OpportunityContactRole
                WHERE OpportunityId IN :oppIds
                ORDER BY IsPrimary DESC, Contact.Name
            ]) {
                OppGroup g = groups.get(String.valueOf(r.OpportunityId));
                Person p = new Person(r.Contact.Id, r.Contact.Name, r.Contact.Email, r.Role);
                if (r.IsPrimary && g.primary == null) g.primary = p;
                else g.others.add(p);
            }
        }
        if (groups.containsKey('none')) {
            OppGroup g = groups.get('none');
            for (Contact c : [
                SELECT Id, Name, Email, Title FROM Contact
                WHERE AccountId = :accountId AND Email != null ORDER BY Name LIMIT 500
            ]) {
                g.accountContacts.add(new Person(c.Id, c.Name, c.Email, c.Title));
            }
        }

        // One editable box per source: To (Primary contact, Customer EmailId), CC (CSR, Account Owner, Opportunity Owner).
        if (!groups.isEmpty()) {
            Account b = branch(accountId);
            Map<Id, Opportunity> oppMap = opps(oppIds);
            for (OppGroup g : groups.values()) {
                g.sources = recipients(b, g.opportunityId == null ? null : oppMap.get(g.opportunityId), g.primary);
            }
        }

        // Opportunities A-Z, the no-Opportunity group last.
        List<OppGroup> out = new List<OppGroup>();
        List<String> names = new List<String>();
        Map<String, OppGroup> byName = new Map<String, OppGroup>();
        for (OppGroup g : groups.values()) {
            if (g.opportunityId == null) continue;
            String k = g.opportunityName + '|' + g.key;
            names.add(k);
            byName.put(k, g);
        }
        names.sort();
        for (String k : names) out.add(byName.get(k));
        if (groups.containsKey('none')) out.add(groups.get('none'));
        return out;
    }

    /**
     * Sends one email for one group to exactly the To and CC typed on the screen (prefilled, editable).
     * Tracking (activity + Last Emailed To) goes to the first To address that is a Contact of this
     * Opportunity / Account, the Primary first; without one the email still goes out untracked.
     */
    @AuraEnabled
    public static String send(Id accountId, Id opportunityId, List<Id> invoiceIds, String toEmails, String ccEmails) {
        List<String> to = parseEmails(toEmails, 'To', 100);
        List<String> cc = parseEmails(ccEmails, 'CC', 25);
        if (to.isEmpty()) {
            throw fail('Add at least one To email.');
        }
        // Only invoices of this Account (and of this Opportunity, when given) can be sent.
        List<Id> allowed = new List<Id>();
        for (Dispatch__c d : [
            SELECT Id, SalesOrder__r.Opportunity__c FROM Dispatch__c
            WHERE Id IN :invoiceIds AND SO_Account_Name__c = :accountId
        ]) {
            if (d.SalesOrder__r?.Opportunity__c == opportunityId) allowed.add(d.Id);
        }
        InvoiceEmailService.Response r = InvoiceEmailService.sendInvoices(
            accountId, allowed, trackingContact(accountId, opportunityId, to), to, cc);
        if (r.success != true) {
            throw fail(r.message);
        }
        return r.message;
    }

    /** First To address that is a Contact of the Opportunity (Primary first) or of the Account. */
    private static Id trackingContact(Id accountId, Id opportunityId, List<String> to) {
        if (opportunityId != null) {
            for (OpportunityContactRole r : [
                SELECT ContactId, Contact.Email FROM OpportunityContactRole
                WHERE OpportunityId = :opportunityId AND Contact.Email IN :to
                ORDER BY IsPrimary DESC LIMIT 1
            ]) {
                return r.ContactId;
            }
        }
        for (Contact c : [SELECT Id FROM Contact WHERE AccountId = :accountId AND Email IN :to ORDER BY Name LIMIT 1]) {
            return c.Id;
        }
        return null;
    }

    @TestVisible
    private static List<String> parseEmails(String raw) { return parseEmails(raw, 'CC', 25); }

    private static List<String> parseEmails(String raw, String field, Integer max) {
        List<String> out = new List<String>();
        if (String.isBlank(raw)) return out;
        for (String part : raw.split('[,;\\s]+')) {
            String e = part.trim();
            if (String.isBlank(e)) continue;
            if (!EMAIL.matcher(e).matches()) {
                throw fail('Not a valid ' + field + ' email: ' + e);
            }
            if (!out.contains(e.toLowerCase())) out.add(e.toLowerCase());
        }
        if (out.size() > max) {
            throw fail('At most ' + max + ' ' + field + ' emails.');
        }
        return out;
    }

    private static AuraHandledException fail(String msg) {
        AuraHandledException e = new AuraHandledException(msg);
        e.setMessage(msg); // so getMessage() is readable in tests and logs
        return e;
    }
}