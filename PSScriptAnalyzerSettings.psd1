@{
    Severity = @('Error', 'Warning')

    # Keep the rules that do not fit this WPF app out of CI noise, not out of the codebase.
    ExcludeRules = @(
        # This is a desktop app, not a cmdlet module. Internal helpers do not need -WhatIf.
        'PSUseShouldProcessForStateChangingFunctions'

        # WPF handlers receive $sender and $eventArgs, which PowerShell treats as automatic variables.
        'PSAvoidAssignmentToAutomaticVariable'

        # Names such as Update-Buttons and Get-LaunchSettings follow the launcher's existing vocabulary.
        'PSUseSingularNouns'

        # WPF delegates bind sender and event args positionally. A handler that only reads the
        # event args still has to declare the leading sender parameter.
        'PSReviewUnusedParameter'
    )
}
