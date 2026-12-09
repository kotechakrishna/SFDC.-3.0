@IsTest
private class AccountExportPdfControllerTest {

    @TestSetup
    static void setup() {
        Account acc = new Account(
            Name = 'Test Export Account',
            CurrencyIsoCode = 'INR'
        );
        insert acc;
    }

    @IsTest
    static void loadsAccountWithFieldSet() {
        Account acc = [SELECT Id FROM Account LIMIT 1];
        PageReference p = Page.AccountExportPdf;
        Test.setCurrentPage(p);
        ApexPages.currentPage().getParameters().put('id', acc.Id);

        AccountExportPdfController ctrl = new AccountExportPdfController();
        System.assertEquals(false, ctrl.hasError, 'Should not have error');
        System.assertEquals('Test Export Account', ctrl.accountName);
        System.assertNotEquals(null, ctrl.fieldRows, 'Field rows should not be null');
    }

    @IsTest
    static void handlesBlankId() {
        PageReference p = Page.AccountExportPdf;
        Test.setCurrentPage(p);

        AccountExportPdfController ctrl = new AccountExportPdfController();
        System.assertEquals(true, ctrl.hasError);
        System.assertEquals('No Account ID provided.', ctrl.errorMessage);
    }

    @IsTest
    static void handlesInvalidId() {
        PageReference p = Page.AccountExportPdf;
        Test.setCurrentPage(p);
        ApexPages.currentPage().getParameters().put('id', '001000000000000AAA');

        AccountExportPdfController ctrl = new AccountExportPdfController();
        // Either error from query or empty result
        System.assertEquals(true, ctrl.hasError);
    }
}