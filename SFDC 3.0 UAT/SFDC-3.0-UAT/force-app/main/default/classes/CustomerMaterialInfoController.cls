// CustomerMaterialInfoController: Controller for the customerMaterialInfo LWC component.
// Fetches SAP customer-material info records (customer part numbers per material) for an Account.
// Used on the Account record page (auto-fetch by Account.AccountNumber) and as a standalone tab
// (customer number entered in a search box). Clone of ProductStockSearchController for Account.
public with sharing class CustomerMaterialInfoController {

    // Fetches customer material info for a single Account from the record page context.
    // Resolves the SAP customer number from Account.AccountNumber and delegates to the service.
    @AuraEnabled
    public static CustomerMaterialInfoWrapper.Result getCustomerMaterialInfo(Id accountId) {
        CustomerMaterialInfoWrapper.Result result = new CustomerMaterialInfoWrapper.Result();

        if (accountId == null) {
            result.responseBody = 'Error: Account ID is required.';
            result.statusCode = 400;
            result.message = 'Error: Account ID is required.';
            return result;
        }

        String customerNumber = getCustomerNumber(accountId);

        if (String.isBlank(customerNumber)) {
            result.responseBody = 'Error: Account not found or has no Account Number (SAP customer number).';
            result.statusCode = 404;
            result.message = 'Error: Account not found or has no Account Number (SAP customer number).';
            return result;
        }

        return CustomerMaterialInfoService.getCustomerMaterialInfo(customerNumber);
    }

    // Fetches customer material info for a customer number typed in the tab-mode search box.
    @AuraEnabled
    public static CustomerMaterialInfoWrapper.Result getCustomerMaterialInfoByCustomerNumber(String customerNumber) {
        if (String.isBlank(customerNumber)) {
            CustomerMaterialInfoWrapper.Result err = new CustomerMaterialInfoWrapper.Result();
            err.responseBody = 'Error: Customer number is required.';
            err.statusCode = 400;
            err.message = 'Error: Customer number is required.';
            return err;
        }
        return CustomerMaterialInfoService.getCustomerMaterialInfo(customerNumber);
    }

    // Returns the SAP customer number stored on the Account (AccountNumber), or '' when not found/blank.
    // AccountNumber is the field SFtoSAPTransformer sends to SAP as CUSTOMER_CODE.
    @TestVisible
    private static String getCustomerNumber(Id accountId) {
        List<Account> accounts = [
            SELECT AccountNumber
            FROM Account
            WHERE Id = :accountId
            LIMIT 1
        ];
        if (accounts.isEmpty() || String.isBlank(accounts[0].AccountNumber)) {
            return '';
        }
        return accounts[0].AccountNumber.trim();
    }
}