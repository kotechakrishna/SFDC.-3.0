public without sharing class GlobalUtility 
{
    
    public static List<String> getOTP() {
        Integer len = 6;
        String str = String.valueOf(Math.abs(Crypto.getRandomLong()));
        String randomNumber = str.substring(0, len);
        System.debug('Random Number: ' + randomNumber);
        List<String> otpList = new List<String>();
        otpList.add(randomNumber);
        System.debug('List: ' + otpList); 
        return otpList;
    }
    
    public static List<String> getRandOTP() {
        Integer len = 4;
        String str = String.valueOf(Math.abs(Crypto.getRandomLong()));
        String randomNumber = str.substring(0, len);
        System.debug('Random Number: ' + randomNumber);
        List<String> otpList = new List<String>();
        otpList.add(randomNumber);
        System.debug('List: ' + otpList);
        return otpList;
    }
    
    
    
    /*
    //This method is use to create application log in exception handling scenario
    public static void logMessage(String logLevel, 
                                  String sourceClass,
                                  String sourceFunction, 
                                  String referenceId,
                                  String referenceInfo,
                                  String logMessage, 
                                  String payLoad,
                                  Exception ex,
                                  long timeTaken)
    {                                                  
        ApplicationLogWrapper msg = new ApplicationLogWrapper();
        msg.source = sourceClass;
        msg.logMessage = logMessage;
        msg.sourceFunction = sourceFunction;
        msg.referenceId = referenceId;
        msg.referenceInfo = referenceInfo;
        msg.payload = payLoad;
        msg.debugLevel = logLevel;
        msg.ex = ex;
        msg.Timer = timeTaken;
        logMessage( msg );                                                 
    }
    
    //we are calling this method in above logMessage method   
    public static void logMessage(ApplicationLogWrapper appLog)
    {
        List<ApplicationLogWrapper> appLogs = new List<ApplicationLogWrapper>();
        appLogs.add ( appLog );
        logMessage ( appLogs );
    }
    
    //we are calling this method in above logMessage method and we are inserting the - application log records
    public static void logMessage(List<ApplicationLogWrapper> appLogs)
    {        
        
        
        List<Application_Log__c> insertAppLogs = new List<Application_Log__c>();       
        for(ApplicationLogWrapper appLog : appLogs)
        {         
            
            
            Application_Log__c log = new Application_Log__c();  
            log.Source__c = appLog.source;
            log.Source_Function__c = appLog.sourceFunction;
            log.Reference_Id__c = appLog.referenceId;
            log.Message__c = appLog.logMessage;
            log.Integration_Payload__c = appLog.payload;
            log.Reference_Info__c = appLog.referenceInfo;  
            
            if(appLog.ex != null)
            {
                
                
                log.Stack_Trace__c = appLog.ex.getStackTraceString();
                log.Message__c = applog.ex.getMessage() + '::::: ' + appLog.logMessage;
                //log.Exception_Type__c = applog.ex.getTypeName();
                
                
            }
            log.Debug_Level__c = appLog.debugLevel;
            log.Log_Code__c = appLog.logCode;
            log.Timer__c = appLog.timer;
            
            insertAppLogs.add(log);
            
        }
        
        if ( insertAppLogs.size() != 0 )
        { fflib_SObjectUnitOfWork uow = new fflib_SObjectUnitOfWork( 
            new List<SObjectType> { Application_Log__c.SObjectType }
        );
         List<string> fieldNamesList = New List<string>{'Source__c','Source_Function__c','Reference_Id__c','Message__c','Integration_Payload__c','Reference_Info__c','Stack_Trace__c','Debug_Level__c','Log_Code__c','Timer__c'};
             
             String sObjectName = 'Application_Log__c';
         Schema.SObjectType objType  = Schema.getGlobalDescribe().get(sObjectName);
         fflib_SecurityUtils.checkInsert(objType,fieldNamesList);
         uow.registerNew(insertAppLogs);
         uow.commitWork();
         //insert insertAppLogs;
         
         
        }
    } */
    
    //This Method is Used For Generating UniqueNumber For Integration RefID
    public static String getUniqueNumber(){
        integer leng=9;
        string  character='0123456789';
        string uniqueid;
        
        for(integer i=0;i<leng;i++){
            integer randomIndex=(integer)Math.floor(math.random()*character.length());
            uniqueid +=character.substring(randomIndex,randomIndex+1);
        }
        return uniqueid.replaceAll('null','');
        
    }
 
    public static date dateChangeFormat(String dateString){
        String strDate = dateString.replace('/','-');
        String[] arrOfStr = strDate.split('-');
        String finalDate = arrOfStr[2]+'-'+arrOfStr[1]+'-'+arrOfStr[0];
        System.debug('finalDate'+finalDate);
        Date finalDate1 = Date.ValueOf(finalDate);
        return finalDate1;
    }
     

    public static String dateChangeFormatforOVD(String dateString){
        String strDate = dateString.replace('/','-');
        String[] arrOfStr = strDate.split('-');
        String finalDate = arrOfStr[2]+'-'+arrOfStr[1]+'-'+arrOfStr[0];
        System.debug('finalDate'+finalDate);
        //Date finalDate1 = Date.ValueOf(finalDate);
        return finalDate;
    }
    
    public static String dateChangeFormat(date dateString){
        String strDate = String.valueOf(dateString).replace('-','/');
        String[] arrOfStr = strDate.split('/');
        String finalDate = arrOfStr[2]+'/'+arrOfStr[1]+'/'+arrOfStr[0];
        //Date finalDate1 = Date.ValueOf(finalDate);
        return finalDate;
    }
     public static String dateChangeFormater(date dateStringVal){
        String strDate = String.valueOf(dateStringVal).replace('/','-');
        String[] arrOfStr = strDate.split('-');
        String finalDate2 = arrOfStr[2]+'-'+arrOfStr[1]+'-'+arrOfStr[0];
        return finalDate2;
    }
    public static String dateChangeForm(string dateStringValue){
        String strDate = String.valueOf(dateStringValue);
        String[] arrOfStr = strDate.split('-');
        String finalDate3 = arrOfStr[2]+'-'+arrOfStr[1]+'-'+arrOfStr[0];
        return finalDate3;
                

    }
    public static String convertDT(String dateStr) {  
        // Split the input string  
        List<String> dateParts = dateStr.split('-');  
          
        // Assuming the input format is always DD-MM-YYYY  
        if (dateParts.size() != 3) {  
            throw new IllegalArgumentException('Invalid date format. Expected format is DD-MM-YYYY');  
        }  
  
        // Extract day, month, and year  
        String day = dateParts[0];  
        Integer month = Integer.valueOf(dateParts[1]);  
        String year = dateParts[2];  
  
        // Convert the month number to a month abbreviation  
        String monthStr = getMonthAbbreviation(month);  
        String finalDate4 = dateParts[2]+'-'+ monthStr +'-'+dateParts[0];

        // Return the new date format  
        return   finalDate4;
    }  
  
    private static String getMonthAbbreviation(Integer month) {  
        if (month == 1) {  
            return 'JAN';  
        } else if (month == 2) {  
            return 'FEB';  
        } else if (month == 3) {  
            return 'MAR';  
        } else if (month == 4) {  
            return 'APR';  
        } else if (month == 5) {  
            return 'MAY';  
        } else if (month == 6) {  
            return 'JUN';  
        } else if (month == 7) {  
            return 'JUL';  
        } else if (month == 8) {  
            return 'AUG';  
        } else if (month == 9) {  
            return 'SEP';  
        } else if (month == 10) {  
            return 'OCT';  
        } else if (month == 11) {  
            return 'NOV';  
        } else if (month == 12) {  
            return 'DEC';  
        } else {  
            throw new IllegalArgumentException('Invalid month number');  
        }  
    } 
    // Call this method with Number to convert
    public Static String getNumberTOWordConvertion(Decimal num) {

        Decimal junkVal = num;
        Decimal junkValPaisa = junkVal - Math.floor(junkVal);
        junkVal = Math.floor(junkVal);

        String obStr = junkVal.toPlainString();
        String[] numReversed = obStr.split('');
        String[] actnumber = reverse(numReversed);
        String firstHalf = convertInWords(numReversed, actnumber);

        Integer tmp = Math.round(junkValPaisa * 100);
        junkValPaisa = (Decimal)tmp / 100; System.debug('jj :' + junkValPaisa);
        String paisaStr = junkValPaisa.toPlainString();
        String secondHalf;
        if (paisaStr == '0') {
            secondHalf = '';
        } else if (paisaStr.length() != 4) {
            paisaStr = paisaStr + '0';
            paisaStr = paisaStr.substring(2);
            String [] numReversedPaisa = paisaStr.split('');
            String[] actnumberPaisa = reverse(numReversedPaisa);
            secondHalf = convertInWords(numReversedPaisa, actnumberPaisa);
        } else {
            paisaStr = paisaStr.substring(2);
            String [] numReversedPaisa = paisaStr.split('');
            String[] actnumberPaisa = reverse(numReversedPaisa);
            secondHalf = convertInWords(numReversedPaisa, actnumberPaisa);
        }

        String SumOFHalves = '';

        if (secondHalf.length() > 4) {
            firstHalf = firstHalf.replace('Only', 'And ');
            secondHalf = secondHalf.replace('Only', 'Paisa Only');
            SumOFHalves = firstHalf + secondHalf;
        } else {
            firstHalf = firstHalf.replace('Only', 'Only');
            SumOFHalves = firstHalf;
        }

        // IF amount has any value
        if (SumOFHalves.length() > 5) {
            return SumOFHalves;
        } else {
            return '';
        }
    }
    // Method reverse the number
    public Static List<String> reverse(List<String> strToRev) {
        List<String> revList = new List<String>();
        for (Integer i = strToRev.size() - 1; i >= 0; i--) {
            revList.add(strToRev.get(i));
        }
        revList.add('');
        return revList;
    }

    public Static String convertInWords(String[] numRev, String[] actnum) {
        List<String> iWords = new List<String> {'Zero', ' One', ' Two', ' Three', ' Four', ' Five', ' Six', ' Seven', ' Eight', ' Nine'};
        List<String> ePlace = new List<String> {' Ten', ' Eleven', ' Twelve', ' Thirteen', ' Fourteen', ' Fifteen', ' Sixteen', ' Seventeen', ' Eighteen', ' Nineteen'};
        List<String> tensPlace = new List<String> {'dummy', ' Ten', ' Twenty', ' Thirty', ' Forty', ' Fifty', ' Sixty', ' Seventy', ' Eighty', ' Ninety' };

        Integer iWordsLength = numRev.size();
        String totalWords = '';
        List<String> inWords = new List<String>();
        for (Integer k = 0; k < iWordsLength; k++) {
            inWords.add('');
        }
        String finalWord = '';
        Integer j = 0;

        // Main For loop
        for (Integer i = 0; i < iWordsLength; i++) {

            if (i == 0) {
                if (actnum[i] == '0' || actnum[i + 1] == '1') {
                    inWords[j] = '';
                } else {
                    inWords[j] = iWords[Integer.valueof(actnum[i])];
                }
                inWords[j] = inWords[j] + ' Only';
            } else if (i == 1) {

                if (actnum[i] == '0') {
                    inWords[j] = '';
                } else if (actnum[i] == '1') {
                    inWords[j] = ePlace[Integer.valueof(actnum[i - 1])];
                } else {
                    inWords[j] = tensPlace[Integer.valueof(actnum[i])];
                }
            } else if (i == 2) {
                if (actnum[i] == '0') {
                    inWords[j] = '';
                } else if (actnum[i - 1] != '0' && actnum[i - 2] != '0') {
                    inWords[j] = iWords[Integer.valueof(actnum[i])] + ' Hundred and';
                } else {
                    inWords[j] = iWords[Integer.valueof(actnum[i])] + ' Hundred';
                }
            } else if (i == 3) {
                if (actnum[i] == '0' || actnum[i + 1] == '1') {
                    inWords[j] = '';
                } else {
                    inWords[j] = iWords[Integer.valueof(actnum[i])];
                }
                if (actnum[i + 1] != '0' || Integer.valueof(actnum[i]) > 0) {
                    inWords[j] = inWords[j] + ' Thousand';
                }
            } else if (i == 4) {

                if (actnum[i] == '0') {
                    inWords[j] = '';
                } else if (actnum[i] == '1') {
                    inWords[j] = ePlace[Integer.valueof(actnum[i - 1])];
                } else {
                    inWords[j] = tensPlace[Integer.valueof(actnum[i])];
                }

            } else if (i == 5) {
                if (actnum[i] == '0' || actnum[i + 1] == '1') {
                    inWords[j] = '';
                } else {
                    inWords[j] = iWords[Integer.valueof(actnum[i])];
                }
                if (actnum[i + 1] != '0' || Integer.valueof(actnum[i]) > 0) {
                    inWords[j] = inWords[j] + ' Lakh';
                }
            } else if (i == 6) {

                if (actnum[i] == '0') {
                    inWords[j] = '';
                } else if (actnum[i] == '1') {
                    inWords[j] = ePlace[Integer.valueof(actnum[i - 1])];
                } else {
                    inWords[j] = tensPlace[Integer.valueof(actnum[i])];
                }

            } else if (i == 7) {
                if (actnum[i] == '0' || actnum[i + 1] == '1' ) {
                    inWords[j] = '';
                } else {
                    inWords[j] = iWords[Integer.valueof(actnum[i])];
                }
                inWords[j] = inWords[j] + ' Crore';
            } else if (i == 8) {

                if (actnum[i] == '0') {
                    inWords[j] = '';
                } else if (actnum[i] == '1') {
                    inWords[j] = ePlace[Integer.valueof(actnum[i - 1])];
                } else {
                    inWords[j] = tensPlace[Integer.valueof(actnum[i])];
                }

            }

            j++;
        }
        // End of For loop

        // Reverse the List
        inWords = reverse(inWords);

        for (Integer i = 0; i < inWords.size(); i++) {
            finalWord += inWords[i];
        }

        return finalWord;
    }
    public static void createOmniDocIntMsg(String documentDetailId){
        List<IntgConfig__mdt> intConfigmdt = [SELECT Id,Is_WSO2_Mock__c,Doc_API_for_request__c,Doc_API_for_response__c,Is_Simulated__c,BU__c,Svc__c,Version_Number__c FROM IntgConfig__mdt WHERE Is_Sync__c = false AND Svc__c =: 'TW_Omni_DMS' AND IsActive__c=true];
        IntgMsg__c intMsg = new IntgMsg__c();
                intMsg.Status__c = 'New';
                intMsg.ApiVersion__c = intConfigMdt.Size()>0 ? intConfigMdt[0].Version_Number__c : null;
                intMsg.BU__c = intConfigMdt[0].BU__c;
                intMsg.IsActive__c = true;
                intMsg.Svc__c = intConfigMdt[0].Svc__c;
                intMsg.RefId__c = documentDetailId;
                intMsg.DocApi__c = (intConfigMdt.Size()>0 && intConfigMdt[0].Doc_API_for_request__c)? true : false;
                intMsg.ResDocAPI__c = (intConfigMdt.Size()>0 && intConfigMdt[0].Doc_API_for_response__c)? true : false;
                insert intMsg;
    }
}