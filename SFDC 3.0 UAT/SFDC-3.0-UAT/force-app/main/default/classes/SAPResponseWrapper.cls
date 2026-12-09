public class SAPResponseWrapper {
     @AuraEnabled public String responseBody;
     @AuraEnabled public Integer statusCode;
     @AuraEnabled public String message;
     @AuraEnabled public String payload { get; set; }
}