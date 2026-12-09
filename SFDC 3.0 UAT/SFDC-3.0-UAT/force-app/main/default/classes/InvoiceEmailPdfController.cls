public with sharing class InvoiceEmailPdfController {
    public List<Dispatch__c> invoices { get; private set; }
    public String accountName { get; private set; }
    public String preparedBy { get; private set; }
    public Date generatedOn { get; private set; }
    public Decimal totalAmount { get; private set; }
    public Decimal totalCollected { get; private set; }
    public Decimal totalPending { get; private set; }
    public Integer invoiceCount { get; private set; }
    public String opportunityName { get; private set; }
    public String currencyCode { get; private set; }

    public InvoiceEmailPdfController() {
        invoices = new List<Dispatch__c>();
        generatedOn = Date.today();
        totalAmount = 0;
        totalCollected = 0;
        totalPending = 0;
        invoiceCount = 0;

        String ids = ApexPages.currentPage().getParameters().get('ids');
        if (String.isBlank(ids)) return;

        Set<Id> invIds = new Set<Id>();
        for (String s : ids.split(',')) {
            String t = s.trim();
            if (String.isBlank(t)) continue;
            try { invIds.add((Id) t); } catch (Exception e) { /* skip bad id */ }
        }
        if (invIds.isEmpty()) return;

        invoices = [
            SELECT Name, Invoice_No__c, Invoice_Date__c, INVOICE_AMOUNT__c, Collected_Amount__c,
                   Pending_Amount__c, INVOICE_DUE_DATE__c, Days_Overdue__c, Is_Overdue__c,
                   COLLECT_STATUS__c, CurrencyIsoCode, SO_Account_Name__r.Name, SO_Account_Name__r.Owner.Name,
                   SalesOrder__r.Opportunity__c, SalesOrder__r.Opportunity__r.Name
            FROM Dispatch__c
            WHERE Id IN :invIds
            ORDER BY INVOICE_DUE_DATE__c NULLS LAST
        ];

        invoiceCount = invoices.size();
        for (Dispatch__c i : invoices) {
            if (i.INVOICE_AMOUNT__c != null) totalAmount += i.INVOICE_AMOUNT__c;
            if (i.Collected_Amount__c != null) totalCollected += i.Collected_Amount__c;
        }
        totalPending = totalAmount - totalCollected;

        // Opportunity shown only when every invoice belongs to the same one.
        Set<Id> oppIds = new Set<Id>();
        for (Dispatch__c i : invoices) oppIds.add(i.SalesOrder__r?.Opportunity__c);
        if (oppIds.size() == 1 && !oppIds.contains(null)) {
            opportunityName = invoices[0].SalesOrder__r.Opportunity__r.Name;
        }
        if (!invoices.isEmpty()) currencyCode = invoices[0].CurrencyIsoCode;

        if (!invoices.isEmpty() && invoices[0].SO_Account_Name__r != null) {
            accountName = invoices[0].SO_Account_Name__r.Name;
            if (invoices[0].SO_Account_Name__r.Owner != null) {
                preparedBy = invoices[0].SO_Account_Name__r.Owner.Name;
            }
        }
    }
}