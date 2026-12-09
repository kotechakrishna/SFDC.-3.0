@IsTest
private class InvoiceEmailServiceTest {

    @TestSetup
    static void setup() {
        Account acc = new Account(
            Name = 'Test Branch',
            CurrencyIsoCode = 'INR'
        );
        insert acc;

        Contact con = new Contact(
            LastName = 'Test Contact',
            Email = 'test.contact@example.com',
            AccountId = acc.Id
        );
        insert con;

        Order__c ord = new Order__c(
            SO_Reference_Id__c = 'SO-TEST-001',
            Status__c = 'Confirmed',
            Sales_Org__c = '1100',
            Account__c = acc.Id
        );
        insert ord;

        Order_Line_Item__c oli = new Order_Line_Item__c(
            Order__c = ord.Id,
            Quantity__c = 10,
            Amount__c = 500,
            CurrencyIsoCode = 'INR'
        );
        insert oli;

        Invoice__c inv = new Invoice__c(
            Order_Line_Item__c = oli.Id,
            Amount__c = 500,
            Collected_Amount__c = 0,
            Due_Date__c = Date.today().addDays(-10),
            Status__c = 'Open',
            SAP_Invoice_ID__c = 'SAP-INV-001'
        );
        insert inv;
    }

    @IsTest
    static void sendsEmailSuccessfully() {
        Invoice__c inv = [SELECT Id FROM Invoice__c LIMIT 1];
        Contact c = [SELECT Id FROM Contact LIMIT 1];
        Account a = [SELECT Id FROM Account LIMIT 1];

        InvoiceEmailService.Request req = new InvoiceEmailService.Request();
        req.invoiceIds = String.valueOf(inv.Id);
        req.contactId = String.valueOf(c.Id);
        req.accountId = String.valueOf(a.Id);

        Test.startTest();
        List<InvoiceEmailService.Response> results = InvoiceEmailService.send(new List<InvoiceEmailService.Request>{ req });
        Test.stopTest();

        System.assertEquals(1, results.size(), 'One response expected');
        System.assertEquals(true, results[0].success, 'Email should succeed: ' + results[0].message);
    }

    @IsTest
    static void failsWhenContactHasNoEmail() {
        Account a = [SELECT Id FROM Account LIMIT 1];
        Contact c = new Contact(LastName = 'No Email', AccountId = a.Id);
        insert c;
        Invoice__c inv = [SELECT Id FROM Invoice__c LIMIT 1];

        InvoiceEmailService.Request req = new InvoiceEmailService.Request();
        req.invoiceIds = String.valueOf(inv.Id);
        req.contactId = String.valueOf(c.Id);
        req.accountId = String.valueOf(a.Id);

        List<InvoiceEmailService.Response> results = InvoiceEmailService.send(new List<InvoiceEmailService.Request>{ req });
        System.assertEquals(false, results[0].success);
        System.assert(results[0].message.contains('no email'), 'Expected missing-email error, got: ' + results[0].message);
    }

    @IsTest
    static void failsWhenNoInvoices() {
        Contact c = [SELECT Id FROM Contact LIMIT 1];
        Account a = [SELECT Id FROM Account LIMIT 1];

        InvoiceEmailService.Request req = new InvoiceEmailService.Request();
        req.invoiceIds = '';
        req.contactId = String.valueOf(c.Id);
        req.accountId = String.valueOf(a.Id);

        List<InvoiceEmailService.Response> results = InvoiceEmailService.send(new List<InvoiceEmailService.Request>{ req });
        System.assertEquals(false, results[0].success);
        System.assertEquals('No invoices selected.', results[0].message);
    }

    @IsTest
    static void controllerLoadsInvoices() {
        Invoice__c inv = [SELECT Id FROM Invoice__c LIMIT 1];
        PageReference p = Page.InvoiceEmailPdf;
        Test.setCurrentPage(p);
        ApexPages.currentPage().getParameters().put('ids', inv.Id);

        InvoiceEmailPdfController ctrl = new InvoiceEmailPdfController();
        System.assertEquals(1, ctrl.invoices.size(), 'Controller should load the invoice');
    }

    @IsTest
    static void controllerHandlesBlankIds() {
        PageReference p = Page.InvoiceEmailPdf;
        Test.setCurrentPage(p);
        InvoiceEmailPdfController ctrl = new InvoiceEmailPdfController();
        System.assertEquals(0, ctrl.invoices.size(), 'No ids = empty list');
    }
}