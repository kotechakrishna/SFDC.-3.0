// CreditExposureSearchController: Controller for the creditExposureSearch LWC component.
// Fetches the customer's credit exposure from SAP via CPI for a Credit Management Detail record.
// Sends Credit_Segment (Credit_Segment__c) and Customer_Code (related Account.AccountNumber) to SAP.
public with sharing class CreditExposureSearchController {

    // Endpoint developer name in API_Endpoint__mdt for the Credit Exposure CPI endpoint
    private static final String ENDPOINT_DEV_NAME = 'Credit_Exposure';

    // Fetches credit exposure for the given Credit_Management_Detail__c record.
    // Returns the raw CPI response in SAPResponseWrapper; the LWC parses Credit_Exposure from responseBody.
    @AuraEnabled
    public static SAPResponseWrapper getCreditExposure(Id recordId) {
        if (recordId == null) {
            return error(400, 'Error: Credit Management Detail ID is required.');
        }

        List<Credit_Management_Detail__c> details = [
            SELECT Id, Credit_Segment__c, Account__r.AccountNumber
            FROM Credit_Management_Detail__c
            WHERE Id = :recordId
            WITH USER_MODE
            LIMIT 1
        ];

        if (details.isEmpty()) {
            return error(404, 'Error: Credit Management Detail record not found.');
        }

        Credit_Management_Detail__c detail = details[0];

        if (String.isBlank(detail.Credit_Segment__c)) {
            return error(400, 'Error: Credit Segment is not set on this record.');
        }

        String customerCode = detail.Account__r?.AccountNumber;
        if (String.isBlank(customerCode)) {
            return error(400, 'Error: Related Account is missing or has no Account Number (Customer Code).');
        }

        Map<String, Object> requestMap = new Map<String, Object>{
            'Credit_Segment' => detail.Credit_Segment__c,
            'Customer_Code' => customerCode
        };
        return HttpUtil.sendPostRequest(ENDPOINT_DEV_NAME, JSON.serialize(requestMap));
    }

    // Builds an error response in the same shape as HttpUtil responses.
    private static SAPResponseWrapper error(Integer statusCode, String message) {
        SAPResponseWrapper result = new SAPResponseWrapper();
        result.responseBody = message;
        result.statusCode = statusCode;
        result.message = message;
        return result;
    }
}