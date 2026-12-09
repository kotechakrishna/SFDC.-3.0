public with sharing class ExceptionLogger {

    // Log Exception without related Id
    public static void logException(Exception e){
        logException(e, null);
    }
    
    //Log Exception with related Id
    public static void logException(Exception e, String relatedToId){

        //Get the required info to log the exception
        String stackTrace = e.getStackTraceString().substringBefore('\n');
        String className = stackTrace.substringAfter('.'.substringBefore('.'));
        String methodName = stackTrace.substringBefore('.').substringAfter(className).substringAfter('.');

        //Get Governer limit info
        String QueryLimit = '1. SOQL Queries used / SOQL Queries allowed: '+Limits.getQueries() + '/' + Limits.getLimitQueries();
        String DMLLimit = '2. Number of record queried so far / Number allowed '+ Limits.getDmlRows() + '/' + Limits.getLimitDmlRows();
        String DMLStat = '3. Number of statement DML statement used so far / Number allowed: ' + Limits.getDmlStatements() + '/' + Limits.getLimitDmlStatements();
        String CPUTime = '4. Amount of CPU time (in ms) used so far / CPU usage time (in ms) allowed: '+ Limits.getCpuTime() + '/' + Limits.getLimitCpuTime();

        Error_Log__c exc = new Error_Log__c();
        if(relatedToId != null){
            exc.RelatedToId__c = relatedToId;
        }
        exc.GovernorLimitExecution__c = String.format('{0}\n{1}\n{2}\n{3}', New List<String>{QueryLimit, DMLLimit, DMLStat, CPUTime});
        exc.ExceptionMessage__c = e.getMessage();
        exc.ExceptionType__c = e.getTypeName();
        exc.LineNumber__c = String.valueOf(e.getLineNumber()) ;
        exc.StackTrace__c = e.getStackTraceString();
        exc.MethodName__c = methodName;
        exc.ClassName__c = className;
        insert exc;
        system.debug('exc '+exc.Id);
    }

    //To log error
    public static Error_Log__c logError(String className, String methodName,String exceptionType, String relatedToId, String errorMessage ,Boolean isReturn){

        Error_Log__c error = new Error_Log__c();
        if(relatedToId != null){
            error.RelatedToId__c = relatedToId;
        }
        if(exceptionType != null){
            error.ExceptionType__c=exceptionType;
        }
        error.MethodName__c = methodName;
        error.ClassName__c = className;
        error.ErrorMessage__c = errorMessage;
        if(isReturn == false){
             insert error;
        }
        else{
             return error;
        }
        return null;
       

    }

    public static void logErrorList(List<Error_Log__c> listOfErrorLog){
        insert listOfErrorLog;
    }
}