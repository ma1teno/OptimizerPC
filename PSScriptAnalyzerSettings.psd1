@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        'PSAvoidUsingWriteHost'                        # консольные инструменты пишут цветной текст для человека
        'PSUseApprovedVerbs'                           # короткие имена: Ok, Warn, Fail, Ask
        'PSUseShouldProcessForStateChangingFunctions'  # подтверждение — в окне приложения, а не через -WhatIf
        'PSAvoidGlobalVars'                            # $global:OptLang — язык общий для всех скриптов
        'PSUseSingularNouns'
        'PSAvoidUsingPositionalParameters'
        'PSAvoidUsingComputerNameHardcoded'            # Test-NetConnection www.microsoft.com — проверка интернета
        'PSUseDeclaredVarsMoreThanAssignments'         # общие переменные подключаемых файлов (dot-source)
        'PSReviewUnusedParameter'                      # фоновые задачи окна получают одинаковый набор параметров
    )
}
