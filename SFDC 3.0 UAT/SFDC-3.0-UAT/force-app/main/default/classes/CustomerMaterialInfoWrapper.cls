// CustomerMaterialInfoWrapper: Typed request/response wrapper for the SAP Customer Material Info service.
// Mirrors the SAP RFC WSDL ZGBSDWS_SFDC_CUST_MAT_INFO (function module ZGBSDFM_SFDC_CUST_MAT_INFO) one-to-one.
// CPI exposes the RFC as JSON, so XSD element names are kept verbatim as JSON keys.
public class CustomerMaterialInfoWrapper {

    // Request payload: xsd:element ZGBSDFM_SFDC_CUST_MAT_INFO
    public class MaterialInfoRequest {
        // I_CUSTOMER (char10, minOccurs=0): SAP customer number (Account.AccountNumber)
        public String I_CUSTOMER;
    }

    // One row of E_DATA: xsd:complexType ZGBSDST_SFDC_CUST_MAT_INFO
    public class Item {
        @AuraEnabled public String KUNNR; // char10 - Customer number
        @AuraEnabled public String VKORG; // char4  - Sales organization
        @AuraEnabled public String VTWEG; // char2  - Distribution channel
        @AuraEnabled public String MATNR; // char40 - Material number
        @AuraEnabled public String MAKTX; // char40 - Material description
        @AuraEnabled public String KDMAT; // char35 - Customer material number
        @AuraEnabled public String POSTX; // char40 - Item text
    }

    // Result returned to the LWC. Same shape as SAPResponseWrapper (statusCode / message / responseBody / payload)
    // plus the typed rows parsed from ZGBSDFM_SFDC_CUST_MAT_INFOResponse.E_DATA.item.
    public class Result {
        @AuraEnabled public Integer statusCode;
        @AuraEnabled public String message;
        @AuraEnabled public String customerNumber;
        @AuraEnabled public String responseBody;
        @AuraEnabled public String payload;
        @AuraEnabled public List<Item> items = new List<Item>();
    }
}