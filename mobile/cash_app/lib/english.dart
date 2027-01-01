/// La versión en inglés de cada texto de la app. Una prueba avisa si falta alguna o si sobra.
/// Los {} se llenan en el mismo orden, o en el que digan sus números: {2}.
const english = <String, String>{
  'Cancelar': 'Cancel',
  'Guarda tu código de recuperación': 'Save your recovery code',
  'Código para {}': 'Code for {}',
  'Es la forma de volver a entrar si olvidas tu contraseña. Anótalo fuera de este dispositivo: no se vuelve a mostrar.':
      'It is your way back in if you forget your password. Write it down outside this device: it is not shown again.',
  'Entrégaselo solo a {}. Sirve para poner una contraseña nueva en "¿Olvidaste tu contraseña?". Su código anterior ya no funciona.':
      'Give it only to {}. It sets a new password in "Forgot your password?". Their previous code no longer works.',
  'Copiar': 'Copy',
  'Ya lo guardé': 'I saved it',
  'Contraseña': 'Password',
  'Quitar a {}': 'Remove {}',
  'Dejará de ver este hogar. Sus movimientos se quedan aquí. Conserva su cuenta, con un hogar propio y vacío.':
      'They will stop seeing this household. Their transactions stay here. They keep their account, with an empty household of their own.',
  'Sus movimientos se quedan.': 'Their transactions stay.',
  'Quitar': 'Remove',
  'Salir del hogar': 'Leave the household',
  'Dejarás de ver estos datos y tendrás un hogar propio y vacío. Tus movimientos se quedan aquí. Para volver necesitas otra invitación.':
      'You will stop seeing this data and will have an empty household of your own. Your transactions stay here. To come back you need another invitation.',
  'Salir': 'Leave',
  'Hacer titular a {}': 'Make {} the owner',
  '{} podrá invitar y quitar personas, también a ti, y crear códigos para que alguien recupere su contraseña. Tú dejarás de poder hacerlo, y solo {} podrá devolverte la titularidad.':
      '{} will be able to invite and remove people, you included, and create codes so that someone can recover their password. You will no longer be able to, and only {} can make you the owner again.',
  'Hacer titular': 'Make owner',
  'tu@correo.com': 'you@email.com',
  'Quitar del hogar': 'Remove from the household',
  'Olvidó su contraseña': 'Forgot their password',
  'Opciones de {}': 'Options for {}',
  '¿Te invitaron a otro hogar?': 'Were you invited to another household?',
  'Enlace o código de invitación': 'Invitation link or code',
  'Solo si tu hogar todavía no tiene datos.':
      'Only if your household has no data yet.',
  'Unirme': 'Join',
  'Mi código de recuperación': 'My recovery code',
  'Crea otro si no guardaste el tuyo.':
      'Create another one if you did not save yours.',
  'Crear otro código': 'Create another code',
  'El código anterior dejará de funcionar.':
      'The previous code will stop working.',
  'Crear código': 'Create code',
  'Un momento...': 'One moment...',
  'Hay más personas en tu hogar. Primero elige "Hacer titular" en el menú de una de ellas.':
      'There are more people in your household. First choose "Make owner" in the menu of one of them.',
  'Se borra tu cuenta. Lo que anotaste se queda en el hogar, con tu nombre. No se puede deshacer.':
      'Your account is deleted. What you recorded stays in the household, with your name. This cannot be undone.',
  'Se borran tu cuenta y todo lo anotado{}. No se puede deshacer. Si quieres conservarlo, guarda antes una copia.':
      'Your account and everything recorded{} are deleted. This cannot be undone. If you want to keep it, save a backup first.',
  ' en tu hogar': ' in your household',
  ' en este dispositivo': ' on this device',
  'Eliminar mi cuenta': 'Delete my account',
  'Borra tu cuenta y tus datos.': 'Deletes your account and your data.',
  'Tu cuenta se eliminó.': 'Your account was deleted.',
  'Hay datos guardados en este dispositivo':
      'There is data saved on this device',
  'Puedes copiarlos a tu hogar mientras esté vacío. La copia de este dispositivo no se borra.':
      'You can copy it to your household while it is empty. The copy on this device is not deleted.',
  'Pasar los datos de {}': 'Copy the data from {}',
  'Escribe la contraseña que {} usaba en este dispositivo.':
      'Enter the password that {} used on this device.',
  'Pasar datos': 'Copy data',
  'No hay conexión con el servidor.': 'There is no connection to the server.',
  'No hay conexión con el servidor. Revisa si el cambio se guardó antes de repetirlo.':
      'There is no connection to the server. Check whether the change was saved before you repeat it.',
  'Tu sesión venció. Vuelve a entrar.': 'Your session expired. Sign in again.',
  'Demasiados intentos. Espera un minuto y vuelve a probar.':
      'Too many attempts. Wait a minute and try again.',
  'El servidor no pudo completar la acción.':
      'The server could not complete the action.',
  'Ingresa tu nombre completo.': 'Enter your full name.',
  'El correo o el código de recuperación no es correcto.':
      'The email or the recovery code is not correct.',
  'Ingresa un correo electrónico válido.': 'Enter a valid email address.',
  'La contraseña debe tener al menos 8 caracteres.':
      'The password must have at least 8 characters.',
  'Las contraseñas no coinciden.': 'The passwords do not match.',
  'Este correo ya está registrado. Cambia a "Iniciar Sesión".':
      'This email is already registered. Switch to "Sign in".',
  'Correo o contraseña incorrectos. Si eres nuevo, pulsa "Crear Cuenta".':
      'Wrong email or password. If you are new, tap "Create account".',
  'Control financiero personal y familiar': 'Personal and family finances',
  'Iniciar Sesión': 'Sign in',
  'Crear Cuenta': 'Create account',
  'Lo que anotaste sigue guardado en este dispositivo. Ahora {} usa un servidor para compartir el hogar: crea una cuenta, puede ser con el mismo correo, y al entrar podrás pasar esos datos.':
      'What you recorded is still saved on this device. {} now uses a server to share the household: create an account, even with the same email, and once you are in you can copy that data.',
  'Recuperar mi Contraseña': 'Recover my password',
  'Crear mi Cuenta desde Cero': 'Create my account',
  'Ingresa con tus Credenciales': 'Sign in to your account',
  'Tu Nombre Completo': 'Your full name',
  'Ej. Alex Ejemplo': 'E.g. Alex Example',
  'Correo Electrónico': 'Email',
  'Código de recuperación': 'Recovery code',
  'Si no lo guardaste, quien es titular del hogar puede darte otro.':
      'If you did not save it, the owner of the household can give you another one.',
  'Lo recibiste al crear tu cuenta.':
      'You received it when you created your account.',
  'Contraseña nueva': 'New password',
  'Confirmar Contraseña': 'Confirm the password',
  'Invitación (opcional)': 'Invitation (optional)',
  'Pega el enlace o código para unirte a un hogar.':
      'Paste the link or code to join a household.',
  'Conectando...': 'Connecting...',
  'Cambiar contraseña': 'Change password',
  'Crear cuenta': 'Create account',
  'Volver a iniciar sesión': 'Back to sign in',
  '¿Olvidaste tu contraseña?': 'Forgot your password?',
  'La copia es de una versión más nueva de {}. Actualiza la app y vuelve a intentarlo.':
      'The backup is from a newer version of {}. Update the app and try again.',
  'Ese archivo no es una copia de seguridad de {}.':
      'That file is not a {} backup.',
  'Esa copia es de un hogar compartido, y esta versión de {} guarda los datos solo en este dispositivo.':
      'That backup is from a shared household, and this version of {} keeps the data only on this device.',
  'No se pudo restaurar la copia. Tus datos siguen como estaban.':
      'The backup could not be restored. Your data is as it was.',
  'Copia de {}': '{} backup',
  'Copia de seguridad': 'Backup',
  'Este navegador puede borrar tus datos si pasas siete días sin abrir la página. Desde la pantalla de inicio no los borra.':
      'This browser can delete your data if you do not open the page for seven days. From the Home Screen it does not.',
  'Toca Compartir, que puede estar dentro de "···", y elige "Agregar a Inicio".':
      'Tap Share, which may be inside "···", and choose "Add to Home Screen".',
  'Primero, agrega {} a tu pantalla de inicio':
      'First, add {} to your Home Screen',
  'Luego abre {} desde ahí.': 'Then open {} from there.',
  'Pasa {} a tu pantalla de inicio': 'Move {} to your Home Screen',
  '1. Guarda aquí una copia.': '1. Save a backup here.',
  '3. Abre {} desde ahí, crea tu cuenta y toca "Restaurar una copia".':
      '3. Open {} from there, create your account, and tap "Restore a backup".',
  'Guarda una copia de tus datos': 'Save a backup of your data',
  'Están solo en este dispositivo, y todavía no has guardado ninguna copia.':
      'It is only on this device, and you have not saved a backup yet.',
  'Están solo en este dispositivo. Tu última copia es del {}.':
      'It is only on this device. Your last backup is from {}.',
  'Última copia: {}': 'Last backup: {}',
  'Los datos del hogar están en el servidor. Guarda una copia de vez en cuando, por si se pierden. Cualquiera que abra el archivo puede leerlos, así que guárdalo en un lugar privado.':
      'The data of the household is on the server. Save a backup from time to time, in case it is lost. Anyone who opens the file can read it, so keep it somewhere private.',
  'Tus datos están solo en este dispositivo. Guarda una copia para no perderlos, o para pasarlos a otro. Cualquiera que abra el archivo puede leerlos, así que guárdalo en un lugar privado.':
      'Your data is only on this device. Save a backup so that you do not lose it, or to move it to another device. Anyone who opens the file can read it, so keep it somewhere private.',
  'Guardar una copia': 'Save a backup',
  'Restaurar una copia': 'Restore a backup',
  'Una copia se restaura en un hogar vacío, y lo hace quien es titular.':
      'A backup is restored in an empty household, by its owner.',
  '1 movimiento': '1 transaction',
  '{} movimientos': '{} transactions',
  ' Pasa todo a tu hogar, menos las demás personas y los dispositivos vinculados.':
      ' It copies everything to your household, except the other people and the linked devices.',
  ' Reemplaza todo lo que tienes ahora en este dispositivo.':
      ' It replaces everything you have now on this device.',
  'Restaurar la copia': 'Restore the backup',
  'La copia es del {} y tiene {}.{}': 'The backup is from {} and has {}.{}',
  'Restaurar': 'Restore',
  'Copia restaurada.': 'Backup restored.',
  'Ese archivo de Excel tiene contraseña. Ábrelo, copia las filas con sus títulos y pégalas aquí.':
      'That Excel file has a password. Open it, copy the rows with their titles and paste them here.',
  'No se pudo leer ese archivo de Excel. Ábrelo, copia las filas con sus títulos y pégalas aquí.':
      'That Excel file could not be read. Open it, copy the rows with their titles and paste them here.',
  'Es un PDF. En la página de tu banco, descarga los movimientos en Excel, CSV o texto.':
      'It is a PDF. On the website of your bank, download the transactions as Excel, CSV or text.',
  'Hay {} movimientos. Trae hasta {} a la vez, por ejemplo mes por mes.':
      'There are {} transactions. Import up to {} at a time, for example month by month.',
  'El archivo abarca más de dos años. Trae un periodo más corto.':
      'The file covers more than two years. Import a shorter period.',
  'Escribe un saldo válido o déjalo vacío.':
      'Enter a valid balance or leave it empty.',
  'Saldo actualizado.': 'Balance updated.',
  'Movimientos guardados: {}.': 'Transactions saved: {}.',
  'Traer movimientos del banco': 'Import from the bank',
  'Revisa antes de guardar': 'Check before saving',
  'Descarga tus movimientos en la página de tu banco, en Excel, CSV o texto, y elige aquí el archivo. También puedes copiar las filas con sus títulos y pegarlas abajo.':
      'Download your transactions from the website of your bank, as Excel, CSV or text, and choose the file here. You can also copy the rows with their titles and paste them below.',
  'Cuenta': 'Account',
  'Elegir el archivo': 'Choose the file',
  'O pega aquí las filas': 'Or paste the rows here',
  'Revisar': 'Check',
  '{} en el archivo': '{} in the file',
  '{} parecen ya anotados': '{} look already recorded',
  '{} filas no se pudieron leer': '{} rows could not be read',
  ' • Parece ya anotado': ' • Looks already recorded',
  'Elige la categoría': 'Choose the category',
  'Es tu ingreso fijo: {}': 'It is your recurring income: {}',
  'Es tu pago fijo: {}': 'It is your recurring bill: {}',
  'Saldo de hoy según el banco (USD)': 'Balance at the bank today (USD)',
  'Lo que debes hoy según el banco (USD)':
      'What you owe today, according to the bank (USD)',
  'La cuenta queda con este saldo. Si lo dejas vacío, se suman y restan los movimientos.':
      'The account ends with this balance. If you leave it empty, the transactions are added and subtracted.',
  'Volver': 'Back',
  'Guardar': 'Save',
  'Actualizar saldo': 'Update balance',
  'Guardar {}': 'Save {}',
  'No encontré los títulos de las columnas. Hace falta una fila con "Fecha" y con "Valor", "Monto" o "Débito" y "Crédito".':
      'The titles of the columns were not found. There must be a row with "Date" and with "Amount", or "Debit" and "Credit". They can also be in Spanish.',
  'No encontré movimientos en el archivo.':
      'There are no transactions in the file.',
  'El archivo no dice qué es gasto y qué es ingreso. Lo que no está claro quedó como gasto.':
      'The file does not say what is an expense and what is income. What is not clear was left as an expense.',
  'Cambiar gastos por ingresos': 'Swap expenses and income',
  'Vino de {}': 'It came from {}',
  'Pasó a {}': 'It went to {}',
  'No es un ingreso, es un gasto': 'Not income, it is an expense',
  'No es un gasto, es un ingreso': 'Not an expense, it is income',
  '{} al {}': '{} to {}',
  '1 tarea': '1 chore',
  '{} tareas': '{} chores',
  'ganó {}': 'earned {}',
  'usó {}': 'used {}',
  'se le quitaron {}': '{} taken away',
  'Semanas de {}': '{}\'s weeks',
  'No se pudo cargar el resumen.': 'The summary could not be loaded.',
  'Semana anterior': 'Previous week',
  'Esta semana': 'This week',
  'Semana siguiente': 'Next week',
  'No hizo tareas ni usó minutos.': 'No chores done and no minutes used.',
  'Tareas hechas': 'Chores done',
  'Minutos ganados': 'Minutes earned',
  'Minutos usados': 'Minutes used',
  'Minutos quitados': 'Minutes taken away',
  'Lunes a viernes': 'Monday to Friday',
  'Sábado y domingo': 'Saturday and Sunday',
  'El límite de hoy es de {} y ya se usó.':
      'The limit for today is {} and it has been used.',
  'El horario para usar el tiempo es de {} a {}.':
      'Screen time can be used from {} to {}.',
  'sin límites': 'no limits',
  'hasta {} por día': 'up to {} a day',
  'de {} a {}': 'from {} to {}',
  'Lunes a viernes: {}\nFin de semana: {}': 'Monday to Friday: {}\nWeekend: {}',
  'Vuelve a entrar para continuar.': 'Sign in again to continue.',
  'Para vincular otro dispositivo hace falta conectar la app a un servidor.':
      'To link another device, the app must be connected to a server.',
  'Ese perfil ya no existe.': 'That profile no longer exists.',
  'Esa tarea ya no existe.': 'That chore no longer exists.',
  'Ya hay un perfil con ese nombre.':
      'There is already a profile with that name.',
  'Esta tarea no toca hoy.': 'This chore is not for today.',
  'Esta tarea ya está marcada como hecha.':
      'This chore is already marked as done.',
  'Esta tarea ya fue revisada.': 'This chore was already reviewed.',
  'No tiene tantos minutos disponibles.':
      'There are not that many minutes available.',
  'No quedan minutos disponibles.': 'There are no minutes left.',
  'Tareas que dan tiempo de uso': 'Chores that earn screen time',
  'Agrega a tus hijos o hijas, crea sus tareas y decide cuántos minutos gana cada una. Los minutos cuentan cuando tú apruebas.':
      'Add your children, create their chores and decide how many minutes each one earns. The minutes count when you approve.',
  'Agregar hijo/a': 'Add a child',
  'Nueva tarea': 'New chore',
  'Ideas de tareas': 'Chore ideas',
  'Elegir de una lista': 'Choose from a list',
  'Tender la cama': 'Make the bed',
  'Guardar los juguetes': 'Put the toys away',
  'Poner la mesa': 'Set the table',
  'Lavar los platos': 'Wash the dishes',
  'Leer un rato': 'Read for a while',
  'Dar de comer a la mascota': 'Feed the pet',
  'Hacer los deberes': 'Do homework',
  'Preparar la mochila': 'Pack the school bag',
  'Ordenar el cuarto': 'Tidy the bedroom',
  'Barrer la casa': 'Sweep the house',
  'Sacar la basura': 'Take out the trash',
  'Regar las plantas': 'Water the plants',
  'Doblar y guardar la ropa': 'Fold and put away the clothes',
  'Ayudar a cocinar': 'Help with the cooking',
  'Limpiar el baño': 'Clean the bathroom',
  'Marca las que quieras. Después puedes cambiar sus minutos y sus días.':
      'Check the ones you want. You can change their minutes and days later.',
  'Ya están todas en la lista de tareas.':
      'They are all in the list of chores already.',
  '¿Quién las hace?': 'Who does them?',
  'Elige quién hará las tareas.': 'Choose who will do the chores.',
  'Elige al menos una tarea.': 'Choose at least one chore.',
  'Agregar tareas': 'Add chores',
  'Por aprobar ({})': 'To approve ({})',
  'Por aprobar: {}': 'To approve: {}',
  'Tareas de hoy': 'Chores for today',
  'Tareas de hijos e hijas': 'Children\'s chores',
  'Avisa una vez al día de las tareas que faltan':
      'Tells you once a day the chores that are left',
  'Aviso diario en este teléfono': 'Daily reminder on this phone',
  'Una vez al día, con las tareas que faltan.':
      'Once a day, with the chores that are left.',
  'Cada día desde las {}, con las tareas que faltan. Puede tardar un poco en llegar.':
      'Every day from {}, with the chores that are left. It can take a while to arrive.',
  'Cambiar la hora': 'Change the time',
  'Falta terminarla': 'Not finished',
  'Aprobar': 'Approve',
  'Cambiar nombre': 'Change name',
  'Nombre': 'Name',
  'Completa este dato.': 'Fill in this field.',
  'Desvincular dispositivos': 'Unlink devices',
  'Los dispositivos de {} dejarán de mostrar sus tareas. Si tenían el bloqueo activo, se quita cuando abran {} con conexión.':
      '{}\'s devices will stop showing their chores. If the lock was on, it goes away when they open {} with a connection.',
  'Desvincular': 'Unlink',
  'Eliminar a {}': 'Delete {}',
  'Se borran sus tareas, sus minutos y su historial. No se puede deshacer.':
      'Their chores, minutes and history are deleted. This cannot be undone.',
  'Eliminar': 'Delete',
  'Pasar el dispositivo a {}': 'Hand the device to {}',
  'Solo verá sus tareas y sus minutos. Para volver a tu cuenta hace falta tu contraseña.':
      'They will only see their chores and minutes. You need your password to return to your account.',
  'Continuar': 'Continue',
  'Parar': 'Stop',
  'Usar tiempo': 'Use time',
  'Usando su tiempo: quedan {}': 'Using their time: {} left',
  '{} disponibles': '{} available',
  'Dar o quitar minutos': 'Give or take away minutes',
  'Límites de uso': 'Time limits',
  'Resumen semanal': 'Weekly summary',
  'Ver historial': 'See history',
  'Vincular su dispositivo': 'Link their device',
  'Todavía no se puede: {} guarda todo solo en este dispositivo. Mientras tanto, {} puede ver aquí sus tareas y sus minutos con "Pasarle este dispositivo".':
      'Not possible yet: {} keeps everything on this device only. Meanwhile, {} can see their chores and minutes here with "Hand over this device".',
  'Pasarle este dispositivo': 'Hand over this device',
  'Todavía no tiene tareas.': 'No chores yet.',
  ' • Por aprobar': ' • To approve',
  ' • Hecha': ' • Done',
  ' • Hoy no toca': ' • Not today',
  'Hecha': 'Done',
  'Editar {}': 'Edit {}',
  'Vincular el dispositivo de {}': 'Link {}\'s device',
  'En su dispositivo, abre {} y toca "Es el dispositivo de un hijo o hija". Escribe este código, que vence en 15 minutos y sirve una vez:':
      'On their device, open {} and tap "This is a child\'s device". Enter this code, which expires in 15 minutes and works once:',
  'Para bloquear las demás apps en un Android, instala en él la versión de {} con bloqueo:':
      'To lock the other apps on an Android device, install the version of {} with the lock on it:',
  'Copiar código': 'Copy code',
  'Listo': 'Done',
  'Escribe la tarea.': 'Enter the chore.',
  'Los minutos deben estar entre 1 y {}.':
      'The minutes must be between 1 and {}.',
  'Elige quién hará la tarea.': 'Choose who will do the chore.',
  'Elige al menos un día.': 'Choose at least one day.',
  'Eliminar tarea': 'Delete chore',
  'Si está por aprobar, también se quita. Los minutos ya ganados se quedan.':
      'If it is waiting for approval, that goes away too. The minutes already earned stay.',
  'Editar tarea': 'Edit chore',
  'Tarea': 'Chore',
  'Ej. Ordenar el cuarto': 'E.g. Tidy the bedroom',
  'Minutos que gana': 'Minutes it earns',
  '¿Qué días?': 'Which days?',
  '¿Quién la hace?': 'Who does it?',
  'Guardar tarea': 'Save chore',
  'Escribe un número entre 1 y {}.': 'Enter a number between 1 and {}.',
  'Minutos de {}': '{}\'s minutes',
  'Dar': 'Give',
  'Minutos': 'Minutes',
  'Motivo (opcional)': 'Reason (optional)',
  'La hora final debe ser después de la inicial, el mismo día.':
      'The end must be after the start, on the same day.',
  'Máximo por día': 'Maximum per day',
  'Minutos por día': 'Minutes per day',
  'Solo en un horario': 'Only at certain hours',
  'Desde {}': 'From {}',
  'Hasta {}': 'Until {}',
  'Límites de {}': '{}\'s limits',
  'Los minutos que no alcance a usar se quedan guardados para otro día.':
      'The minutes they do not get to use are saved for another day.',
  'Otros límites el fin de semana': 'Other limits at the weekend',
  'Sin límites el sábado y el domingo.': 'No limits on Saturday and Sunday.',
  'Guardar límites': 'Save limits',
  'Historial de {}': '{}\'s history',
  'Todavía no ha ganado ni usado minutos.': 'No minutes earned or used yet.',
  'Es el dispositivo de un hijo o hija': 'This is a child\'s device',
  'Vincular este dispositivo': 'Link this device',
  'Tu mamá, papá o quien te cuida ve el código en {}: Tareas, el menú junto a tu nombre, "Vincular su dispositivo".':
      'Your mom, your dad or whoever takes care of you can see the code in {}: Chores, the menu next to your name, "Link their device".',
  'Código': 'Code',
  'Vincular': 'Link',
  'Desvincular este dispositivo': 'Unlink this device',
  'Dejará de mostrar las tareas. Para volver a vincularlo hace falta otro código.':
      'It will stop showing the chores. To link it again you need another code.',
  'Volver a la cuenta de la persona adulta': 'Return to the adult\'s account',
  'Escribe la contraseña de {}.': 'Enter the password for {}.',
  'La contraseña no es correcta.': 'The password is not correct.',
  'Hola, {}': 'Hi, {}',
  'Actualizar': 'Refresh',
  'Para la persona adulta': 'For the adult',
  'Bloqueo del dispositivo': 'Device lock',
  'Descargar la versión nueva': 'Download the new version',
  'Cargando tus tareas...': 'Loading your chores...',
  'El bloqueo está apagado': 'The lock is off',
  'Pide a una persona adulta que lo active en el menú de arriba.':
      'Ask an adult to turn it on in the menu above.',
  'Te quedan': 'Time left',
  'Se acabó el tiempo': 'Time is up',
  'Tienes': 'You have',
  'Parar y guardar lo que queda': 'Stop and save what is left',
  '{} Tus minutos se quedan guardados.': '{} Your minutes stay saved.',
  'Ahora puedes usar hasta {}.': 'You can now use up to {}.',
  'Usar mi tiempo': 'Use my time',
  'Haz tus tareas para ganar más minutos.':
      'Do your chores to earn more minutes.',
  'Mis tareas': 'My chores',
  'No tienes tareas por ahora.': 'You have no chores for now.',
  'Hoy no te toca ninguna tarea.': 'You have no chores today.',
  'Esperando que la aprueben': 'Waiting for approval',
  'Ganaste {}': 'You earned {}',
  'Falta terminarla • Ganas {}': 'Not finished yet • Earns {}',
  'Ganas {}': 'Earns {}',
  'Ya la hice': 'I did it',
  'Esperando al servidor. Si nadie lo usaba, tarda cerca de un minuto en despertar.':
      'Waiting for the server. If nobody was using it, it takes about a minute to wake up.',
  'Opciones': 'Options',
  'Editar': 'Edit',
  'Fecha: hoy': 'Date: today',
  'Fecha: {}': 'Date: {}',
  'Tarjetas y Diferidos': 'Installments',
  'Metas de Ahorro': 'Savings goals',
  'Meses': 'Months',
  'Mis Compras Diferidas y Tarjetas': 'My card purchases in installments',
  '+ Nuevo Diferido': '+ New purchase',
  'Aún no has registrado compras diferidas. Usa el botón "+ Nuevo Diferido" para llevar el control de tus cuotas y fechas de corte.':
      'You have no purchases in installments yet. Add one with "+ New purchase" to keep track of its installments and dates.',
  'Eliminar {}': 'Delete {}',
  'Corte: Día {} | Pago: Día {}': 'Closes: day {} | Due: day {}',
  'Cuota: {}/mes': 'Installment: {}/month',
  'Pagadas: {}/{} cuotas • Saldo restante: {}':
      'Paid: {}/{} installments • Left to pay: {}',
  'Registrar Cuota Pagada': 'Record an installment',
  'Mis Metas de Ahorro': 'My savings goals',
  '+ Nueva Meta': '+ New goal',
  'Crea tu primera meta de ahorro (ej. Fondo de Emergencia, Vacaciones, Vehículo) pulsando "+ Nueva Meta".':
      'Create your first savings goal (e.g. emergency fund, holidays, car) with "+ New goal".',
  'Para llegar a tiempo, ahorra {} al mes.':
      'To get there on time, save {} a month.',
  'Ahorrado: {} de {} ({}%)': 'Saved: {} of {} ({}%)',
  'Abonar': 'Add savings',
  'Registrar Nueva Compra Diferida': 'New purchase in installments',
  'Tarjeta de Crédito (Ej. Visa Pichincha, Diners)':
      'Credit card (e.g. Visa Pichincha, Diners)',
  'Descripción de la Compra': 'What you bought',
  'Monto Total (USD)': 'Total amount (USD)',
  'Plazo (Meses)': 'Term (months)',
  'Día de Corte (1-31)': 'Closing day (1-31)',
  'Día Máx. Pago (1-31)': 'Last day to pay (1-31)',
  'Guardar Diferido': 'Save purchase',
  'Nueva Meta de Ahorro': 'New savings goal',
  'Editar meta': 'Edit goal',
  'Nombre de la Meta (Ej. Fondo de Emergencia, Viaje)':
      'Name of the goal (e.g. Emergency fund, Trip)',
  'Monto Objetivo (USD)': 'Target amount (USD)',
  'Ahorrado hasta hoy (USD)': 'Saved until today (USD)',
  'Fecha meta: {}': 'Target date: {}',
  'Guardar Meta': 'Save goal',
  'Abonar a {}': 'Add savings to {}',
  'Monto (USD)': 'Amount (USD)',
  'Marca el avance de la meta. No cambia tus saldos.':
      'It marks the progress of the goal. It does not change your balances.',
  'Guardar abono': 'Save amount',
  'Usa de 4 a 8 números.': 'Use 4 to 8 digits.',
  'Los dos PIN no son iguales.': 'The two PINs are not the same.',
  'Crea un PIN': 'Create a PIN',
  'PIN de la persona adulta': 'PIN of the adult',
  'Solo tú debes conocerlo. Sirve para cambiar o quitar el bloqueo en {}.':
      'Only you should know it. It changes or removes the lock in {}.',
  'Solo tú debes conocerlo. Sirve para abrir los ajustes de este dispositivo y para quitar el bloqueo.':
      'Only you should know it. It opens the settings of this device and removes the lock.',
  'Repite el PIN': 'Repeat the PIN',
  'Esta versión de {} no bloquea las demás apps. Descarga la versión con bloqueo e instálala encima de esta, sin borrarla. Las tareas y los minutos se quedan.':
      'This version of {} does not lock the other apps. Download the version with the lock and install it over this one, without deleting it. The chores and the minutes stay.',
  'Cerrar': 'Close',
  'Descargar': 'Download',
  'Bloqueo activo': 'The lock is on',
  'Falta un permiso de {}': '{} still needs to give permission',
  'Bloqueo apagado': 'The lock is off',
  'Las demás apps solo se abren mientras {} usa sus minutos.':
      'The other apps only open while {} uses their minutes.',
  'Qué hace {} con el permiso': 'What {} does with the permission',
  'Para bloquear, {} usa Tiempo en Pantalla de Apple. iOS cierra las demás apps y no le dice a {} cuáles son ni cuáles se usan. También impide borrar apps y cambiar la hora de este dispositivo mientras el bloqueo esté activo.':
      'To lock, {} uses Screen Time from Apple. iOS closes the other apps and does not tell {} which ones they are or which ones are used. It also stops anyone from deleting apps or changing the time of this device while the lock is on.',
  'Para bloquear, {} usa el servicio de accesibilidad de Android. Con él sabe qué app está abierta y muestra su pantalla de bloqueo encima. No lee lo que hay en la pantalla ni lo que se escribe, y no guarda ni envía a nadie qué apps se usan.':
      'To lock, {} uses the accessibility service of Android. With it, the app knows which app is open and shows its lock screen on top. It does not read what is on the screen or what is typed, and it does not save or send to anyone which apps are used.',
  'Aceptar y crear un PIN': 'Accept and create a PIN',
  'Apagar el bloqueo': 'Turn off the lock',
  'Activa el permiso': 'Turn on the permission',
  '1. Toca "Abrir accesibilidad", elige la opción que empieza con "{}" y actívala.\n2. Si Android dice que el ajuste está restringido, toca "Información de la app", abre el menú de arriba, elige "Permitir ajustes restringidos" y repite el paso 1.':
      '1. Tap "Open accessibility", choose the option that starts with "{}" and turn it on.\n2. If Android says that the setting is restricted, tap "App information", open the menu at the top, choose "Allow restricted settings" and repeat step 1.',
  'Abrir accesibilidad': 'Open accessibility',
  'Información de la app': 'App information',
  'Apps siempre permitidas': 'Apps that are always allowed',
  'El teléfono y las llamadas de emergencia nunca se bloquean. Los ajustes piden tu PIN.':
      'The phone and emergency calls are never locked. The settings ask for your PIN.',
  'Da el permiso': 'Give the permission',
  '1. Este dispositivo debe usar la cuenta infantil de Apple de tu hijo o hija, dentro de tu grupo En familia.\n2. Toca "Dar permiso" y firma con tu propia cuenta de Apple cuando iOS lo pida.':
      '1. This device must use the Apple child account of your son or daughter, inside your Family Sharing group.\n2. Tap "Give permission" and sign with your own Apple account when iOS asks for it.',
  'Dar permiso': 'Give permission',
  'Ninguna elegida.': 'None chosen.',
  '1 app elegida.': '1 app chosen.',
  '{} apps elegidas.': '{} apps chosen.',
  'El teléfono y las apps que marques en Ajustes > Tiempo en Pantalla > Siempre permitido nunca se bloquean.':
      'The phone and the apps you choose in Settings > Screen Time > Always Allowed are never locked.',
  'Elegir apps': 'Choose apps',
  'Ingresa el nombre y un correo electrónico válido.':
      'Enter the name and a valid email address.',
  'Ingresa el nombre.': 'Enter the name.',
  'Enlace copiado. Envíaselo a {}; vence en 7 días.':
      'Link copied. Send it to {}; it expires in 7 days.',
  'Modo Familiar Activo ({} personas compartiendo)':
      'Family mode ({} people sharing)',
  'Modo Personal Activo (1 sola persona registrada)':
      'Personal mode (only 1 person)',
  'Los gastos de todas las personas se suman y se calcula cuánto corresponde a cada una.':
      'The expenses of every person are added up to work out how much each one has to put in.',
  'Pasa automáticamente a Modo Familiar cuando hay más de una persona. Entonces verás los gastos de cada una y el reparto.':
      'It changes to Family mode automatically when there is more than one person. Then you will see the expenses of each one and the split.',
  'Invitar a tu hogar': 'Invite to your household',
  'Todavía no se puede: {} guarda tus datos solo en este dispositivo. Más adelante podrás enviar desde aquí un enlace, y cada persona entrará desde su teléfono con su propia cuenta.':
      'Not possible yet: {} keeps your data only on this device. Later you will be able to send a link from here, and each person will come in from their own phone with their own account.',
  'Agregar una persona': 'Add a person',
  '{} de {}': '{} of {}',
  'Nombre del Familiar': 'Name of the person',
  'Correo Electrónico del Familiar': 'Email of the person',
  'Sirve para anotar quién hizo cada gasto en este dispositivo.':
      'Use it to record who made each expense on this device.',
  'Crear invitación': 'Create invitation',
  'Agregar': 'Add',
  'Invitaciones Pendientes de Aceptación': 'Invitations not accepted yet',
  'Todavía no se une': 'Has not joined yet',
  'Copiar enlace': 'Copy link',
  'Integrantes Activos en la Cuenta': 'People in this household',
  '{}Gastos registrados: {}': '{}Expenses recorded: {}',
  'Titular': 'Owner',
  'No se pudo guardar el archivo.': 'The file could not be saved.',
  'El {} faltarían {} para pagar {}.': 'On {} you would be {} short to pay {}.',
  'Próximos {} días': 'Next {} days',
  'Anota tus pagos fijos y tu sueldo en Billeteras para ver aquí si te alcanza el dinero.':
      'Add your recurring bills and your salary in Wallets to see here whether your money is enough.',
  'Te alcanza para todos tus pagos.': 'You have enough for all your payments.',
  'Te alcanza para todos tus pagos. Cuando menos tendrás es el {}: {}.':
      'You have enough for all your payments. The least you will have is on {}: {}.',
  ' Tampoco cuenta {}, que todavía no llega.':
      ' It does not count {} either, which has not arrived yet.',
  ' Agrega tu sueldo en Billeteras, con "+ Ingreso Fijo", para contarlo también.':
      ' Add your salary in Wallets, with "+ Recurring income", to count it too.',
  'Hoy tienes {}{}. No cuenta los gastos del día a día.{}{}':
      'Today you have {}{}. This does not count day-to-day expenses.{}{}',
  ', sin los {} que debes en tarjetas': ', without the {} you owe on cards',
  'Atrasado': 'Late',
  '{} • Quedan {}': '{} • {} left',
  'Ver menos': 'See less',
  'Ver los {}': 'See all {}',
  '{} • Modo Familiar ({} miembros)': '{} • Family mode ({} people)',
  '{} • Modo Personal': '{} • Personal mode',
  'Anotar una factura': 'Record an invoice',
  'Modo Claro': 'Light mode',
  'Modo Oscuro': 'Dark mode',
  'Cerrar sesión': 'Sign out',
  'Tienes {} movimientos por enviar. Se quedan en este dispositivo y se envían cuando vuelvas a entrar aquí con tu cuenta.':
      'You have {} transactions to send. They stay on this device and are sent when you sign in here again with your account.',
  'Hoy': 'Today',
  'Billeteras & Rubros': 'Wallets and categories',
  'Diferidos, Metas & 50/30/20': 'Installments, goals and 50/30/20',
  'Familia': 'Family',
  'Tareas': 'Chores',
  '{} Movimientos por enviar: {}.': '{} Transactions to send: {}.',
  'Reintentar': 'Try again',
  'Cargando los datos de tu hogar...': 'Loading the data of your household...',
  'Todavía no se cargaron tus datos.': 'Your data has not loaded yet.',
  'Billeteras': 'Wallets',
  'Copiloto': 'Copilot',
  'Registrar': 'Record',
  'Hace falta conexión para traer todos los movimientos.':
      'All the transactions can only be read with a connection.',
  'No se pudo completar': 'It could not be completed',
  'Entendido': 'Got it',
  'Guardando...': 'Saving...',
  'El movimiento ya no existe.': 'The transaction no longer exists.',
  'Este movimiento paga una cuota, así que su monto no se puede cambiar.':
      'This transaction pays an installment, so its amount cannot be changed.',
  'Este movimiento paga un pago fijo, así que su fecha debe quedar en el mismo mes.':
      'This transaction pays a recurring bill, so its date must stay in the same month.',
  'Ese movimiento ya no se puede usar.':
      'That transaction can no longer be used.',
  'Ya existe una cuenta con ese nombre.':
      'There is already an account with that name.',
  'Ya existe una categoría con ese nombre.':
      'There is already a category with that name.',
  'La categoría tiene pagos o ingresos fijos, así que no se puede eliminar.':
      'The category has recurring bills or income, so it cannot be deleted.',
  'Cada cuota debe ser de al menos un centavo.':
      'Each installment must be at least one cent.',
  'Para invitar a alguien hace falta conectar la app a un servidor.':
      'To invite someone, the app must be connected to a server.',
  'Ya hay una persona con ese nombre.':
      'There is already a person with that name.',
  'Un hogar admite hasta {} personas.': 'A household can have up to {} people.',
  'Para esto hace falta conectar la app a un servidor.':
      'For this, the app must be connected to a server.',
  'Sin conexión. Ves los datos del {}.':
      'There is no connection. This is the data from {}.',
  'Esa cuenta ya no existe.': 'That account no longer exists.',
  'Esa categoría ya no existe.': 'That category no longer exists.',
  ' El saldo no se cambió. Cuando se envíen, corrígelo en Billeteras.':
      ' The balance was not changed. Once they are sent, correct it in Wallets.',
  'Faltan {} movimientos por enviar. Los verás marcados en Hoy.{}':
      '{} transactions are still to be sent. You will see them marked in Today.{}',
  'El saldo no se cambió, porque esta cuenta tiene movimientos sin enviar. Cuando se envíen, corrígelo en Billeteras.':
      'The balance was not changed, because this account has transactions to send. Once they are sent, correct it in Wallets.',
  'Los movimientos se guardaron, pero el saldo no se cambió. Corrígelo en Billeteras.':
      'The transactions were saved, but the balance was not changed. Correct it in Wallets.',
  'Podrás cambiarlo cuando llegue al servidor. Si no quieres esperar, elimínalo y anótalo otra vez.':
      'You can change it once it reaches the server. If you do not want to wait, delete it and record it again.',
  'Ese movimiento todavía no llega al servidor. Vuelve a intentarlo cuando se envíe.':
      'That transaction has not reached the server yet. Try again once it is sent.',
  'Invita a la persona a tu hogar.': 'Invite the person to your household.',
  'Tienes movimientos por enviar a este hogar. Espera a que se envíen o elimínalos.':
      'You have transactions to send to this household. Wait until they are sent, or delete them.',
  'Llega hoy': 'Arrives today',
  'Llega mañana': 'Arrives tomorrow',
  'Fecha': 'Date',
  'Cuenta destino': 'To account',
  'Se esperaba el {}': 'It was expected on {}',
  'Se esperaba el día {}': 'It was expected on day {}',
  'Llega en {} días': 'Arrives in {} days',
  'Se paga el día {}': 'To pay on day {}',
  'Vence hoy': 'Due today',
  'Vence mañana': 'Due tomorrow',
  'Venció ayer': 'It was due yesterday',
  'Venció hace {} días': 'It was due {} days ago',
  'Vence en {} días': 'Due in {} days',
  'Para atender': 'Needs your attention',
  'Mira tus próximos {} días': 'See your next {} days',
  'Recibir': 'Receive',
  'Pagar': 'Pay',
  'Queda 1 pago más este mes.': 'There is 1 more payment this month.',
  'Quedan {} pagos más este mes.': 'There are {} more payments this month.',
  'Pasaste el presupuesto por {}': 'You went over the budget by {}',
  'Te quedan {} de {}': 'You have {} left of {}',
  '¿Ya lo anotaste?': 'Did you already record it?',
  'Es este': 'This one',
  'Para quedar a mano este mes': 'To settle up this month',
  'Todavía no hay gastos este mes.': 'There are no expenses this month yet.',
  'Todas las personas han puesto lo mismo.':
      'Every person has put in the same.',
  '{} paga {} a {}': '{} pays {} to {}',
  'Gastos del mes: {}. A cada persona le tocan {}, si cada una pagó con su propio dinero.':
      'Expenses this month: {}. The share of each person is {}, if each one paid with their own money.',
  'Compara estos datos con la factura antes de guardar.':
      'Compare this with the invoice before you save it.',
  'No se pudo abrir la cámara. Revisa que tenga permiso, o elige una foto.':
      'The camera could not be opened. Check that it is allowed, or choose a photo.',
  'No se pudieron abrir tus fotos.': 'Your photos could not be opened.',
  'No encontramos el total en la foto. Escríbelo tú, o prueba con otra más de cerca y con buena luz.':
      'We did not find the total in the photo. Type it, or try another photo, closer and with good light.',
  'Factura XML': 'XML invoice',
  'Ese no es el XML de una factura electrónica del SRI.':
      'That is not the XML of an SRI electronic invoice.',
  'Tomar foto': 'Take a photo',
  'Elegir foto': 'Choose a photo',
  'Abrir XML': 'Open XML',
  ' Google, que hizo el lector, recibe datos técnicos de su uso, nunca la foto ni lo que dice.':
      ' Google, which made the reader, receives technical data about its use, never the photo or what it says.',
  'La foto se lee en este dispositivo. No se guarda ni se envía a nadie.{}':
      'The photo is read on this device. It is not saved or sent to anyone.{}',
  'Las fotos se leen en la app para teléfonos.':
      'The app for phones reads photos.',
  'Leyendo la foto...': 'Reading the photo...',
  'Comercio': 'Shop',
  'Total (USD)': 'Total (USD)',
  'Incluye \${} de IVA.': 'Includes \${} of VAT.',
  'Ya anotaste un gasto de ese monto ese día: {}.':
      'You already recorded an expense of that amount on that day: {}.',
  'Pagada con': 'Paid with',
  'Categoría': 'Category',
  'También puedes pegar el XML aquí': 'You can also paste the XML here',
  'Guardar factura': 'Save invoice',
  'Escribe el total de la factura.': 'Enter the total of the invoice.',
  'Te deben {}': 'You are owed {}',
  'Debes {}': 'You owe {}',
  'Venció': 'It was due',
  'Vence': 'Due',
  '{} el {}': '{} on {}',
  '2. Préstamos y Deudas': '2. Loans and debts',
  '+ Préstamo o Deuda': '+ Loan or debt',
  'Anota aquí el dinero que prestas o que te prestan. No cuenta como gasto ni como ingreso.':
      'Record here the money you lend or borrow. It does not count as an expense or as income.',
  'Te debe {}': 'Owes you {}',
  'Le debes {}': 'You owe {}',
  'Me pagó': 'They paid me',
  'Corregir': 'Correct',
  'Dar por saldado': 'Mark as settled',
  'Saldados: {}': 'Settled: {}',
  'Lo que falta ({}) queda en cero, sin cambiar tus cuentas. Si hubo un pago, anótalo con "{}".':
      'What is left ({}) goes to zero, without changing your accounts. If there was a payment, record it with "{}".',
  'Ya existía, no cambiar mis cuentas':
      'It already existed, do not change my accounts',
  'Poner fecha de pago (opcional)': 'Set a payment date (optional)',
  'Fecha de pago: {}': 'Payment date: {}',
  'Quitar la fecha': 'Remove the date',
  'Escribe el nombre de la persona y el monto.':
      'Enter the name of the person and the amount.',
  'Nuevo préstamo o deuda': 'New loan or debt',
  'Me deben': 'They owe me',
  'Debo': 'I owe',
  '¿A quién le debes?': 'Who do you owe?',
  '¿Quién te debe?': 'Who owes you?',
  'El dinero entró en': 'The money went into',
  'El dinero salió de': 'The money came out of',
  'gasto': 'an expense',
  'ingreso': 'income',
  'Escribe un monto de hasta {}. Un interés se anota aparte, como {}.':
      'Enter an amount of up to {}. Interest is recorded separately, as {}.',
  'Pagar a {}': 'Pay {}',
  '{} me pagó': '{} paid me',
  'Pagar desde': 'Pay from',
  'Recibir en': 'Receive in',
  'La próxima fecha de pago de la tarjeta:': 'The next due date of the card:',
  'Si todavía queda algo por pagar, elige cuándo.':
      'If something is still left to pay, choose when.',
  'Registrar abono': 'Record payment',
  'Corregir préstamo': 'Correct the loan',
  'Persona': 'Person',
  'Cuánto falta (USD)': 'How much is left (USD)',
  'No cambia tus cuentas.': 'It does not change your accounts.',
  '{} · Control de Gastos Personal y Familiar':
      '{} · Personal and family finances',
  'Mes anterior': 'Previous month',
  'Mes siguiente': 'Next month',
  'Ingresos': 'Income',
  'Gastos': 'Expenses',
  'Te quedó': 'Left over',
  'Desde el segundo mes con movimientos verás aquí la comparación.':
      'From the second month with transactions you will see the comparison here.',
  'En qué se fue el dinero': 'Where the money went',
  'Regla 50% Necesidades / 30% Deseos / 20% Ahorro':
      'Rule of 50% needs / 30% wants / 20% savings',
  'Necesidades Básicas (Meta <= 50%)': 'Basic needs (goal <= 50%)',
  'Estilo de Vida y Ocio (Meta <= 30%)': 'Lifestyle and leisure (goal <= 30%)',
  'Ahorro Neto Disponible (Meta >= 20%)': 'Net savings available (goal >= 20%)',
  'Gastos hormiga (hasta \$15)': 'Small expenses (up to \$15)',
  '{} en {}, {} en total. A ese ritmo serían {} al año.':
      '{} in {}, {} in total. At that pace it would be {} a year.',
  'Guardar {} en Excel': 'Save {} in Excel',
  'Gastos personales para el SRI': 'Personal expenses for the SRI',
  'Cuánto gastaste en lo que rebaja tu impuesto a la renta, y cuál es el tope.':
      'How much you spent on what lowers your income tax, and what the limit is.',
  'Gastos para el SRI': 'Expenses for the SRI',
  'Año anterior': 'Previous year',
  'Año siguiente': 'Next year',
  'Cada persona presenta su propio anexo, con sus facturas.':
      'Each person files their own annex, with their own invoices.',
  'Todo el hogar': 'The whole household',
  'Llevas {} de un tope de {}': 'You have {} of a limit of {}',
  'entre {} y {}': 'between {} and {}',
  'Sin el IVA, que no cuenta, son {}.':
      'Without VAT, which does not count, that is {}.',
  'Ya llegaste al tope: más gastos no suben la rebaja.':
      'You have reached the limit: more expenses do not raise the reduction.',
  'Puede que ya llegues al tope.': 'You may have reached the limit.',
  'Te faltan al menos {} para llegar al tope.':
      'You are at least {} short of the limit.',
  'Rebaja estimada: {}': 'Estimated reduction: {}',
  'Es lo que baja tu impuesto a la renta. Con ingresos gravados de hasta {} en {} no se paga ese impuesto, así que no hay nada que rebajar.':
      'It is how much your income tax goes down. With a taxable income of up to {} in {} there is no tax to pay, so there is nothing to reduce.',
  'Cargas familiares': 'Dependants',
  'Tu pareja, tus padres y tus hijos de hasta 21 años o con discapacidad, si dependen de ti y no tienen ingresos gravados.':
      'Your partner, your parents, and your children up to 21 or with a disability, if they depend on you and have no taxable income.',
  'Ninguna': 'None',
  '5 o más': '5 or more',
  'Tú o una carga tiene una discapacidad o una enfermedad catastrófica, rara o huérfana':
      'You or a dependant has a disability, or a catastrophic, rare or orphan disease',
  'Es el tope de {}. El de {} depende de la canasta básica de enero, que se publica en febrero.':
      'This is the limit for {}. The one for {} depends on the basic basket of January, which is published in February.',
  'Hay un mes de {} sin gastos anotados. Puedes traerlos de tu banco.':
      'There is a month of {} with no expenses. You can bring them in from your bank.',
  'Hay {} meses de {} sin gastos anotados. Puedes traerlos de tu banco.':
      'There are {} months of {} with no expenses. You can bring them in from your bank.',
  'Vivienda': 'Housing',
  'Educación, arte y cultura': 'Education, art and culture',
  'Salud': 'Health',
  'Vestimenta': 'Clothing',
  'Alimentación': 'Food',
  'Turismo': 'Tourism',
  'No cuenta': 'Does not count',
  'Falta elegir el tipo': 'Type still to choose',
  'De la casa donde vives: arriendo, luz, agua, gas, teléfono fijo, condominio, predial, arreglos e intereses de la hipoteca.':
      'Of the home where you live: rent, power, water, gas, landline, building fees, property tax, repairs and mortgage interest.',
  'Pensión y matrícula, útiles, uniformes, transporte escolar, cursos, libros, cine, e internet si es para estudiar.':
      'School fees, supplies, uniforms, school transport, courses, books, cinema, and internet if it is for studying.',
  'Médicos, medicinas, exámenes, lentes, seguro médico y veterinario.':
      'Doctors, medicines, tests, glasses, health insurance and vets.',
  'Ropa y zapatos.': 'Clothes and shoes.',
  'Comida, restaurantes, comida de mascotas y pensiones alimenticias.':
      'Food, restaurants, pet food and child support.',
  'Hoteles, pasajes y paseos dentro del Ecuador.':
      'Hotels, tickets and outings within Ecuador.',
  'Gasolina, taxis, celular y lo que no entra en los demás tipos.':
      'Petrol, taxis, mobile phone and whatever does not fit in the other types.',
  'Toca cada gasto y elige en qué tipo va. {} lo recuerda para los que se llaman igual.':
      'Tap each expense and choose its type. {} remembers it for the ones with the same name.',
  '{} gastos, el último el {}': '{} expenses, the last one on {}',
  '¿En qué tipo va "{}"?': 'Which type is "{}"?',
  'También los demás de "{}"': 'The others in "{}" too',
  'Antes de presentarlo': 'Before you file it',
  'Solo sirven las facturas a tu nombre, o al de tu pareja, tus padres o tus hijos que dependen de ti. Las de "Consumidor final" no cuentan.':
      'Only invoices in your name, or in the name of your partner, parents or children who depend on you, are valid. The ones for "Consumidor final" do not count.',
  'El anexo de {} se presenta en febrero de {} en SRI en Línea: Anexos, Anexo de Gastos Personales en línea. El día depende del noveno dígito de tu cédula.':
      'The annex for {} is filed in February {} in SRI en Línea: Anexos, Anexo de Gastos Personales en línea. The day depends on the ninth digit of your ID number.',
  'Ahí ya aparecen muchas de tus facturas electrónicas. Compáralas con esta lista: {} no envía nada al SRI.':
      'Many of your electronic invoices are already there. Compare them with this list: {} sends nothing to the SRI.',
  'Si tienes un empleador, estos totales te sirven también para la proyección de gastos que le entregas.':
      'If you have an employer, these totals also help with the forecast of expenses that you give them.',
  'Guardar en Excel': 'Save in Excel',
  'Abrir SRI en Línea': 'Open SRI en Línea',
  'Resumen': 'Summary',
  'Detalle': 'Details',
  'Tipo de gasto': 'Type of expense',
  'Pagado (USD)': 'Paid (USD)',
  'Sin IVA, al menos (USD)': 'Without VAT, at least (USD)',
  'Sin IVA, hasta (USD)': 'Without VAT, up to (USD)',
  'Total': 'Total',
  'Tope de {}': 'Limit for {}',
  'Rebaja estimada': 'Estimated reduction',
  'IVA (USD)': 'VAT (USD)',
  ' • En {}: {}': ' • In {}: {}',
  '{}% de los gastos{}': '{}% of the expenses{}',
  'Máximo {}': 'Highest {}',
  '{}\nIngresos {}\nGastos {}': '{}\nIncome {}\nExpenses {}',
  'Editar transferencia': 'Edit transfer',
  'Editar ingreso': 'Edit income',
  'Editar gasto': 'Edit expense',
  'Recargar Billetera / Transferir': 'Top up a wallet / Transfer',
  'Registrar Movimiento Real': 'Record a transaction',
  'Gasto': 'Expense',
  'Ingreso': 'Income',
  'Transferir': 'Transfer',
  'Descripción': 'Description',
  'Cuenta Origen': 'From account',
  'Cuenta o Billetera Digital': 'Account or digital wallet',
  'Cuenta o Billetera Destino': 'To account or wallet',
  'Registrado por Integrante': 'Recorded by',
  'Eliminar movimiento': 'Delete transaction',
  'El dinero vuelve a la cuenta de donde salió.':
      'The money goes back to the account it came from.',
  'El saldo de {} queda como si no se hubiera anotado.':
      'The balance of {} will be as if it had not been recorded.',
  'Movimiento eliminado y saldo actualizado.':
      'Transaction deleted and balance updated.',
  'No se pudo enviar: {}': 'It could not be sent: {}',
  'Por enviar • {}': 'To send • {}',
  'Movimientos': 'Transactions',
  'Guardar estos movimientos en un archivo de Excel':
      'Save these transactions in an Excel file',
  'Este mes': 'This month',
  'El mes pasado': 'Last month',
  'Buscar': 'Search',
  'Descripción, categoría, cuenta o monto':
      'Description, category, account or amount',
  'Fechas': 'Dates',
  'Este año': 'This year',
  'Elegir fechas': 'Choose dates',
  'Tipo': 'Type',
  'Ingresos: {}': 'Income: {}',
  'Gastos: {}': 'Expenses: {}',
  'Sin conexión: solo se buscó en los movimientos más recientes, guardados en este dispositivo.':
      'There is no connection: only the most recent transactions, saved on this device, were searched.',
  'Transferencias': 'Transfers',
  'Elige el primer y el último día': 'Choose the first and the last day',
  'Intentar otra vez': 'Try again',
  'Todavía no hay movimientos.': 'There are no transactions yet.',
  'Ningún movimiento cumple lo que buscas.':
      'No transaction matches your search.',
  'Quitar los filtros': 'Clear the filters',
  'Filtrar por {}': 'Filter by {}',
  'Quitar {}': 'Remove {}',
  'Recibir {}': 'Receive {}',
  'Pagar {}': 'Pay {}',
  'Pagar cuota {}/{}': 'Pay installment {}/{}',
  'Registrar ingreso': 'Record income',
  'Registrar pago': 'Record payment',
  'Mañana': 'Tomorrow',
  'vence un pago': 'a payment is due',
  'vencen {} pagos': '{} payments are due',
  'Pagos por vencer': 'Payments that are due',
  'Avisa el día antes y el día en que vence un pago o una cuota':
      'Tells you the day before and the day a bill or an installment is due',
  'Permite las notificaciones de {} en los ajustes del teléfono y vuelve a intentarlo.':
      'Allow the notifications of {} in the settings of the phone and try again.',
  'Avisos en este teléfono': 'Reminders on this phone',
  'Entre las 9 y las 10 de la mañana, el día antes y el día en que vence un pago, una cuota, una tarjeta o un préstamo. También lo que toca hacer o vence en casa, con la anticipación que elijas en cada cosa.':
      'Between 9 and 10 in the morning, the day before and the day a bill, an installment, a card or a loan is due. Also what is due or expires at home, as early as you choose for each thing.',
  'Esa cuenta o categoría ya no existe.':
      'That account or category no longer exists.',
  'Mantenimiento y vencimientos': 'Maintenance and expiry dates',
  'Anota lo que se repite o vence en casa':
      'Record what repeats or expires at home',
  '{} por atender': '{} to take care of',
  'Hecho': 'Done',
  'Venció el {}': 'Expired on {}',
  'Vence el {}': 'Expires on {}',
  'Tocaba el {}': 'It was due on {}',
  'Toca hoy': 'Due today',
  'Toca mañana': 'Due tomorrow',
  'Toca en {} días': 'Due in {} days',
  'Toca el {}': 'Due on {}',
  'No se repite': 'Does not repeat',
  'Cada año': 'Every year',
  'Cada {} años': 'Every {} years',
  'Sin un plazo fijo': 'No fixed period',
  'Solo ese día': 'Only on the day',
  '1 día antes': '1 day before',
  '{} días antes': '{} days before',
  '¿Eliminar {}? Los gastos que anotaste se quedan.':
      'Delete {}? The expenses you recorded stay.',
  'Anota lo que hay que hacer cada cierto tiempo en casa, y los documentos, seguros o garantías que vencen.':
      'Record what has to be done at home from time to time, and the documents, insurance or warranties that expire.',
  'Por atender': 'To take care of',
  'Más adelante': 'Later',
  'Ya hecho': 'Already done',
  'Ideas de mantenimiento': 'Maintenance ideas',
  'Ideas de vencimientos': 'Expiry date ideas',
  'Última vez: {}': 'Last time: {}',
  'Renovar': 'Renew',
  'Ya se hizo': 'It is done',
  '{}: elegir fecha': '{}: choose a date',
  'Escribe un nombre y elige la fecha.': 'Enter a name and choose the date.',
  'Agregar mantenimiento o vencimiento': 'Add maintenance or an expiry date',
  'Hay que hacerlo': 'To do',
  'Tiene vencimiento': 'Expires',
  'Ej. Pasaporte de Ana': "E.g. Ana's passport",
  'Ej. Cambiar el filtro de agua': 'E.g. Change the water filter',
  'Vence el día': 'Expires on',
  'Próxima vez': 'Next time',
  'Se renueva': 'Renewed',
  'Avisar': 'Notify',
  'Nota (opcional)': 'Note (optional)',
  'Ej. quién lo hace o dónde está la factura':
      'E.g. who does it or where the invoice is',
  'Escribe un costo válido, o déjalo vacío.':
      'Enter a valid cost, or leave it empty.',
  'Para anotar el costo hacen falta una cuenta y una categoría.':
      'To record the cost you need an account and a category.',
  'Elige la nueva fecha.': 'Choose the new date.',
  'La próxima fecha debe ser posterior a la fecha en que se hizo.':
      'The next date must be after the date it was done.',
  '¿Cuándo se renovó?': 'When was it renewed?',
  '¿Cuándo se hizo?': 'When was it done?',
  'Ahora vence el': 'It now expires on',
  'Costo en USD (opcional)': 'Cost in USD (optional)',
  'Se anota como gasto.': 'It is recorded as an expense.',
  'Hoy: {}': 'Today: {}',
  'Pronto: {}': 'Soon: {}',
  'Avisa de lo que toca hacer en casa y de lo que vence':
      'Tells you what is due at home and what expires',
  'Lavar la cisterna o el tanque de agua': 'Clean the water tank',
  'Cambiar el filtro de agua': 'Change the water filter',
  'Revisar el calefón y la instalación de gas':
      'Check the water heater and the gas installation',
  'Recargar el extintor': 'Refill the fire extinguisher',
  'Fumigar la casa': 'Fumigate the house',
  'Limpiar los canales del techo': 'Clean the roof gutters',
  'Dar mantenimiento al auto': 'Service the car',
  'Vacunar a la mascota': 'Vaccinate the pet',
  'Cédula': 'National ID card',
  'Pasaporte': 'Passport',
  'Licencia de conducir': "Driver's license",
  'Matrícula del vehículo': 'Vehicle registration',
  'Seguro del vehículo': 'Car insurance',
  'Seguro médico': 'Health insurance',
  'Contrato de arriendo': 'Rental contract',
  'Garantía de un electrodoméstico': 'Appliance warranty',
  'Lista de compras': 'Shopping list',
  'Anota lo que falta en casa': 'Write down what you need at home',
  '{} por comprar': '{} to buy',
  'cerca de {}': 'about {}',
  'Registrar la compra de 1 producto': 'Record the purchase of 1 product',
  'Registrar la compra de {} productos': 'Record the purchase of {} products',
  '{} Puedes marcar productos, y se guardan cuando vuelva la conexión.':
      '{} You can check off products, and they are saved when the connection returns.',
  'Agregar productos': 'Add products',
  'Leche, pan, 2 kg de arroz': 'Milk, bread, 2 kg of rice',
  'Lo que sueles comprar': 'What you usually buy',
  'La lista está vacía. Escribe lo que falta y separa varios productos con comas.':
      'The list is empty. Write what you need, with commas between products.',
  'Marca lo que ya tienes en el carrito':
      'Check what you already have in the cart',
  'Registrar compra ({})': 'Record purchase ({})',
  'Escribe un nombre, y un precio válido o vacío.':
      'Enter a name, and a price that is valid or empty.',
  'Quitar de la lista': 'Remove from the list',
  '¿Quitar {} de la lista de compras?': 'Remove {} from the shopping list?',
  'Editar producto': 'Edit product',
  'Producto': 'Product',
  'Despensa': 'Pantry',
  'Anota lo que hay en casa': 'Write down what you have at home',
  'No falta nada': 'Nothing is missing',
  'Caducados: {}': 'Expired: {}',
  'Por caducar: {}': 'Expiring soon: {}',
  'Por reponer: {}': 'To restock: {}',
  'Hay': 'Enough',
  'Queda poco': 'Running low',
  'Se acabó': 'Ran out',
  'Caduca hoy': 'Expires today',
  'Caduca mañana': 'Expires tomorrow',
  'Caducó ayer': 'Expired yesterday',
  'Caducó hace {} días': 'Expired {} days ago',
  'Caduca en {} días': 'Expires in {} days',
  'Caduca el {}': 'Expires on {}',
  '{} está en la lista de compras.': '{} is on the shopping list.',
  '{} sigue en la lista de compras.': '{} is still on the shopping list.',
  'Agregar lo que hay en casa': 'Add what you have at home',
  'Arroz, aceite, jabón': 'Rice, oil, soap',
  'La despensa está vacía. Escribe lo que siempre tienes en casa y separa varios productos con comas.':
      'The pantry is empty. Write what you always keep at home, with commas between products.',
  'Cuando algo se acabe o quede poco, cámbialo aquí y pasa a la lista de compras. Al registrar la compra, vuelve a "Hay".':
      'When something runs out or is running low, change it here and it goes to the shopping list. When you record the purchase, it goes back to "Enough".',
  'Pasar a la lista de compras ({})': 'Move to the shopping list ({})',
  'En la lista de compras': 'On the shopping list',
  'Cuánto queda de {}': 'How much {} is left',
  'Poner fecha de caducidad (opcional)': 'Set an expiry date (optional)',
  'Escribe un nombre.': 'Enter a name.',
  'Quitar de la despensa': 'Remove from the pantry',
  '¿Quitar {} de la despensa?': 'Remove {} from the pantry?',
  'Ya hay un producto con ese nombre en la despensa.':
      'There is already a product with that name in the pantry.',
  'Cantidad (opcional)': 'Quantity (optional)',
  'Precio total aproximado (opcional)': 'Approximate total price (optional)',
  'Escribe concepto y monto. Ejemplo: "Almuerzo 8.50 deuna" o "Sueldo 1200"':
      'Write what it was and the amount. For example: "Lunch 8.50 deuna" or "Salary 1200"',
  ' en familia': ' as a family',
  'último día del mes': 'last day of the month',
  'quedan {} días': '{} days left',
  'Disponible para gastar hoy{} ({}):': 'Available to spend today{} ({}):',
  'Ya descuenta {} de pagos de este mes':
      '{} of payments this month are already taken off',
  'Ya descuenta {} que debes en tarjetas':
      'The {} you owe on cards are already taken off',
  'Ya descuenta {} de pagos de este mes y {} que debes en tarjetas':
      '{} of payments this month and the {} you owe on cards are already taken off',
  'Debes en Tarjetas': 'Owed on cards',
  '▲ Ingresos del mes: {}': '▲ Income this month: {}',
  '▼ Gastos del mes: {}': '▼ Expenses this month: {}',
  'Patrimonio Total': 'Net worth',
  'Tasa Ahorro: {}%': 'Savings rate: {}%',
  'Bancos y Ahorros': 'Banks and savings',
  'Saldo Billetera Digital': 'Digital wallets',
  'Efectivo Disponible': 'Cash on hand',
  'Registro Rápido en 1 Línea': 'Quick entry in one line',
  'Por: {}': 'By: {}',
  'Factura': 'Invoice',
  'Escribe ej: "Sueldo 1500" o "Almuerzo 6.50 deuna"':
      'Write e.g. "Salary 1500" or "Lunch 6.50 deuna"',
  'Últimos movimientos': 'Latest transactions',
  'Tu cuenta está limpia y lista para usar':
      'Your account is clean and ready to use',
  '¿Ya usabas {} en otro dispositivo o navegador? Trae tus datos con una copia.':
      'Did you already use {} on another device or browser? Bring your data with a backup.',
  'Registra tu saldo inicial en la pestaña "Billeteras" o anota tu primer ingreso/gasto con el botón "+ Registrar".':
      'Record your starting balance in the "Wallets" tab, or your first income or expense with "+ Record".',
  'Buscar y ver todos': 'Search and see all',
  'No se pudo abrir el navegador. Copiamos el enlace para que lo pegues en él.':
      'The browser could not be opened. We copied the link so that you can paste it there.',
  'Hay una versión nueva de {}': 'There is a new version of {}',
  'Descárgala, ábrela e instálala encima de esta. Tus datos se quedan.':
      'Download it, open it and install it over this one. Your data stays.',
  'Ahora no': 'Not now',
  '{} en tu teléfono Android': '{} on your Android phone',
  'Versión {}': 'Version {}',
  'Entra con el mismo correo y la misma contraseña.':
      'Sign in with the same email and the same password.',
  'Los datos de este navegador no pasan solos: guarda una copia aquí y restáurala en el teléfono.':
      'The data in this browser does not move by itself: save a backup here and restore it on the phone.',
  'La app te avisa antes de cada pago. {}':
      'The app tells you before each payment. {}',
  'Es la última.': 'It is the latest one.',
  'Ya está la {}. Instálala encima de esta: tus datos se quedan.':
      '{} is out. Install it over this one: your data stays.',
  'No se pudo ver si hay otra más nueva.':
      'We could not check whether there is a newer one.',
  'Buscando si hay otra más nueva...':
      'Checking whether there is a newer one...',
  '1. Cuentas y Billeteras Digitales': '1. Accounts and digital wallets',
  '+ Billetera Digital': '+ Digital wallet',
  '+ Cuenta': '+ Account',
  'Tipo: {} • Saldo: {}': 'Type: {} • Balance: {}',
  '{} a tu favor, que no se suman a tu dinero':
      '{} in your favor, not added to your money',
  'No debes nada': 'You owe nothing',
  'Editar cuenta': 'Edit account',
  'Eliminar cuenta': 'Delete account',
  '3. Pagos e Ingresos Fijos': '3. Recurring bills and income',
  '+ Nuevo Pago Fijo': '+ Recurring bill',
  '+ Ingreso Fijo': '+ Recurring income',
  'No tienes pagos fijos configurados. Agrega internet, luz, arriendo o colegiaturas con "+ Nuevo Pago Fijo", y tu sueldo con "+ Ingreso Fijo".':
      'You have no recurring bills yet. Add internet, power, rent or school fees with "+ Recurring bill", and your salary with "+ Recurring income".',
  'Recibido': 'Received',
  'Pagado': 'Paid',
  '4. Tipos de Gastos y Presupuestos Mensuales':
      '4. Expense categories and monthly budgets',
  '+ Rubro de Gasto': '+ Expense category',
  '{}, sin tope': '{}, no limit',
  '5. Tipos de Ingresos': '5. Income categories',
  '+ Rubro de Ingreso': '+ Income category',
  'Editar Cuenta / Billetera': 'Edit account / wallet',
  'Nueva Cuenta o Billetera Digital': 'New account or digital wallet',
  'Opción de Saldo / Tipo': 'Type of account',
  'Nombre de la Billetera Digital': 'Name of the digital wallet',
  'Nombre de la Cuenta': 'Name of the account',
  'Ej. Payphone, Deuna, Peigo...': 'E.g. Payphone, Deuna, Peigo...',
  'Ej. Banco Pichincha, Produbanco...': 'E.g. Banco Pichincha, Produbanco...',
  'Saldo Disponible Actual (USD)': 'Current available balance (USD)',
  'Lo que debes hoy (USD)': 'What you owe today (USD)',
  'No es el cupo. Si anotas compras en cuotas en Copiloto, no las sumes aquí.':
      'Not the credit limit. If you record purchases in installments in Copilot, do not add them here.',
  'Escribe un saldo válido.': 'Enter a valid balance.',
  'Nuevo ingreso fijo': 'New recurring income',
  'Nuevo pago fijo': 'New recurring bill',
  'Editar ingreso fijo': 'Edit recurring income',
  'Editar pago fijo': 'Edit recurring bill',
  'Concepto (Ej. Sueldo o pensión)': 'What it is (e.g. salary or pension)',
  'Concepto (Ej. Internet, Arriendo, Seguro)':
      'What it is (e.g. internet, rent, insurance)',
  'Monto de cada pago (USD)': 'Amount of each payment (USD)',
  'Día del mes en que llega (1 al 31)': 'Day of the month it arrives (1 to 31)',
  'Día de vencimiento del mes (1 al 31)':
      'Day of the month it is due (1 to 31)',
  'Se repite': 'Repeats',
  'Mes': 'Month',
  'Uno de los meses en que toca': 'One of the months it falls in',
  'Guardar ingreso fijo': 'Save recurring income',
  'Guardar Pago Fijo': 'Save recurring bill',
  'Nuevo rubro': 'New category',
  'Editar rubro': 'Edit category',
  'Nombre del Rubro de Gasto': 'Name of the expense category',
  'Nombre del Rubro de Ingreso': 'Name of the income category',
  'Presupuesto Mensual Tope (USD)': 'Monthly budget limit (USD)',
  'Escribe 0 para no poner tope.': 'Enter 0 for no limit.',
  'Clasificación Regla 50/30/20': 'Group in the 50/30/20 rule',
  'Guardar Rubro': 'Save category',
  'Escribe un monto válido.': 'Enter a valid amount.',
  'Cada mes': 'Every month',
  'Una vez al año': 'Once a year',
  'Cada {} meses': 'Every {} months',
  'Llega': 'Arrives',
  '{} el día {} • {}': '{} on day {} • {}',
  '{} el {} de {}': '{1} on {3} {2}',
  'aparta {} al mes': 'set aside {} a month',
};

/// La de lo que la app anota con sus propias palabras.
const englishWritten = <String, String>{
  'Banco': 'Bank',
  'Billetera Digital': 'Digital wallet',
  'Efectivo': 'Cash',
  'Tarjeta de Crédito': 'Credit card',
  'Ahorro': 'Savings',
  'Cooperativa': 'Credit union',
  'Préstamo': 'Loan',
  'Cuenta Bancaria Principal': 'Main bank account',
  'Billetera Digital (Payphone / Deuna)': 'Digital wallet (Payphone / Deuna)',
  'Supermercado y Alimentación': 'Groceries and food',
  'Servicios Básicos (Luz/Agua/Internet)': 'Utilities (power, water, internet)',
  'Servicios Básicos': 'Utilities',
  'Educación y Salud': 'Education and health',
  'Transporte y Combustible': 'Transport and fuel',
  'Restaurantes, Salidas y Ocio': 'Restaurants, outings and leisure',
  'Sueldo / Ingreso Principal': 'Salary / main income',
  'Honorarios / Otros Ingresos': 'Fees / other income',
  'Necesidades (50%)': 'Needs (50%)',
  'Deseos / Estilo de Vida (30%)': 'Wants / lifestyle (30%)',
  'Ahorro / Deudas (20%)': 'Savings / debts (20%)',
  'Transferencia': 'Transfer',
  'Factura': 'Invoice',
  'Compras': 'Shopping',
  'General': 'General',
  'Movimiento del banco': 'Bank transaction',
  'Ingreso registrado': 'Income',
  'Una vez': 'Once',
  'Cada día': 'Every day',
  'Cada semana': 'Every week',
  'Minutos extra': 'Extra minutes',
  'Minutos descontados': 'Minutes taken away',
  'Tiempo de uso': 'Screen time',
  'Lunes': 'Monday',
  'Martes': 'Tuesday',
  'Miércoles': 'Wednesday',
  'Jueves': 'Thursday',
  'Viernes': 'Friday',
  'Sábado': 'Saturday',
  'Domingo': 'Sunday',
  'enero': 'January',
  'febrero': 'February',
  'marzo': 'March',
  'abril': 'April',
  'mayo': 'May',
  'junio': 'June',
  'julio': 'July',
  'agosto': 'August',
  'septiembre': 'September',
  'octubre': 'October',
  'noviembre': 'November',
  'diciembre': 'December',
  'Préstamo a {}': 'Loan to {}',
  'Préstamo de {}': 'Loan from {}',
  'Deuda con {}': 'Debt to {}',
  'Tarjeta {}': '{} card',
  'Abono a {}': 'Payment to {}',
  'Abono de {}': 'Payment from {}',
  '{} (cuota {}/{})': '{} (installment {}/{})',
  '{} (IVA: \${})': '{} (VAT: \${})',
  'Transferencia: {} → {}': 'Transfer: {} → {}',
};

/// La de los textos que llegan ya completos, que lee [trFilled].
const englishFilled = <String, String>{
  ...englishWritten,
  // Lo que responde el bloqueo del dispositivo
  'Demasiados intentos. Espera {} min.': 'Too many attempts. Wait {} min.',
  'El PIN no es correcto.': 'The PIN is not correct.',
  'iOS no pudo medir el tiempo, así que las demás apps siguen bloqueadas.':
      'iOS could not measure the time, so the other apps stay blocked.',
  'Este dispositivo no usa una cuenta infantil. Añade a tu hijo o hija a En familia con su propia cuenta de Apple.':
      'This device does not use a child account. Add your child to Family Sharing with their own Apple Account.',
  'No se dio el permiso.': 'The permission was not given.',
  'Hace falta conexión a internet para dar el permiso.':
      'An internet connection is needed to give the permission.',
  'Otra app de control parental ya usa este permiso. Quítaselo primero.':
      'Another parental control app already uses this permission. Remove it from that app first.',
  'Este dispositivo necesita un código de desbloqueo.':
      'This device needs a passcode.',
  'iOS no pudo dar el permiso. Inténtalo de nuevo.':
      'iOS could not give the permission. Try again.',

  // Lo que responde el servidor
  'Un hogar admite hasta {} personas.': 'A household can have up to {} people.',
  'Los minutos deben estar entre 1 y {}.':
      'The minutes must be between 1 and {}.',
  'El horario para usar el tiempo es de {} a {}.':
      'Screen time can be used from {} to {}.',
  'Crea tu propio código con tu contraseña.':
      'Create your own code with your password.',
  'Credenciales inválidas.': 'Wrong email or password.',
  'El código no es correcto, ya se usó o venció. Pide otro.':
      'The code is not correct, was already used or has expired. Ask for another one.',
  'El dato ya existe o está en uso.': 'That already exists or is in use.',
  'El diferido no existe.': 'That purchase in installments does not exist.',
  'El dispositivo ya no está vinculado.': 'The device is no longer linked.',
  'El día debe estar entre 1 y 31.': 'The day must be between 1 and 31.',
  'El hogar no existe.': 'The household does not exist.',
  'El horario debe terminar después de empezar, el mismo día.':
      'The end must be after the start, on the same day.',
  'El mes debe estar entre 1 y 12.': 'The month must be between 1 and 12.',
  'El mes no es válido.': 'The month is not valid.',
  'El monto admite máximo dos decimales.':
      'The amount can have up to two decimals.',
  'El monto debe ser mayor a 0.': 'The amount must be more than 0.',
  'El movimiento no existe.': 'The transaction does not exist.',
  'El nombre o la cantidad es muy largo.':
      'The name or the quantity is too long.',
  'El número de cuotas no es válido.':
      'The number of installments is not valid.',
  'El número de meses debe estar entre 1 y 24.':
      'The number of months must be between 1 and 24.',
  'El pago fijo no existe.': 'The recurring bill does not exist.',
  'El presupuesto no puede ser negativo.': 'The budget cannot be negative.',
  'El tipo debe ser ingreso o gasto. Usa la transferencia entre cuentas para mover dinero.':
      'The type must be income or expense. Use a transfer to move money between accounts.',
  'El correo ya está registrado.': 'The email is already registered.',
  'El correo ya está registrado. Entra con tu cuenta y usa la invitación en la pestaña Familia.':
      'The email is already registered. Sign in with your account and use the invitation in the Family tab.',
  'Esa persona ya no está en el hogar.':
      'That person is no longer in the household.',
  'Esa persona ya pertenece al hogar o ya tiene una invitación.':
      'That person is already in the household or already has an invitation.',
  'Esa tarea ya no está por revisar.':
      'That chore is no longer waiting for approval.',
  'Este diferido ya está pagado por completo.':
      'This purchase is already fully paid.',
  'Este pago ya está registrado este mes.':
      'This payment is already recorded this month.',
  'Este pago ya está registrado en ese mes.':
      'This payment is already recorded in that month.',
  'Falta el identificador de la compra.':
      'The identifier of the purchase is missing.',
  'Falta el nombre o la descripción.':
      'The name or the description is missing.',
  'Falta la categoría.': 'The category is missing.',
  'Falta la cuenta de destino.':
      'The account that receives the money is missing.',
  'Faltan datos para completar la copia.':
      'Some data is missing to complete the copy.',
  'La categoría debe ser de ingreso o de gasto.':
      'The category must be for income or for expenses.',
  'La categoría no corresponde al tipo de movimiento.':
      'The category does not match the type of transaction.',
  'La categoría no existe.': 'The category does not exist.',
  'La categoría tiene movimientos o pagos fijos, así que no se puede eliminar.':
      'The category has transactions or recurring bills, so it cannot be deleted.',
  'La cuenta de destino no existe.':
      'The account that receives the money does not exist.',
  'La cuenta de origen no existe.':
      'The account that the money comes from does not exist.',
  'La cuenta de origen y la de destino deben ser distintas.':
      'The two accounts must be different.',
  'La cuenta no existe.': 'The account does not exist.',
  'La cuenta tiene movimientos, así que no se puede eliminar.':
      'The account has transactions, so it cannot be deleted.',
  'La invitación no es válida, ya se usó, caducó o es para otro correo.':
      'The invitation is not valid, was already used, has expired or is for another email.',
  'La página no es válida.': 'The page is not valid.',
  'La repetición no es válida.': 'The repetition is not valid.',
  'La sesión ya no es válida.': 'The session is no longer valid.',
  'La solicitud no es válida.': 'The request is not valid.',
  'La tarea ya no existe.': 'The chore no longer exists.',
  'Los minutos de una tarea no son válidos.':
      'The minutes of a chore are not valid.',
  'Marca lo que compraste.': 'Check what you bought.',
  'Elige cuánto queda.': 'Choose how much is left.',
  'No hay un hogar activo.': 'There is no active household.',
  'Otra persona cambió este dato. Vuelve a intentarlo.':
      'Another person changed this. Try again.',
  'Otra persona cambió este diferido. Vuelve a intentarlo.':
      'Another person changed this purchase. Try again.',
  'Otra persona cambió la lista. Revísala y vuelve a intentarlo.':
      'Another person changed the list. Check it and try again.',
  'Otra persona registró esta cuota al mismo tiempo.':
      'Another person recorded this installment at the same time.',
  'Otra persona ya revisó esta tarea.':
      'Another person already reviewed this chore.',
  'Hay más personas en tu hogar. Primero pasa la titularidad a una de ellas.':
      'There are more people in your household. First make one of them the owner.',
  'Quien es titular del hogar no puede salir de él. Primero pasa la titularidad a otra persona.':
      'The owner of the household cannot leave it. First make someone else the owner.',
  'Solo quien es titular del hogar puede ayudar a otra persona a entrar.':
      'Only the owner of the household can help another person sign in.',
  'Solo quien es titular del hogar puede cancelar invitaciones.':
      'Only the owner of the household can cancel invitations.',
  'Solo quien es titular del hogar puede invitar.':
      'Only the owner of the household can invite people.',
  'Solo quien es titular del hogar puede pasar datos a él.':
      'Only the owner of the household can copy data to it.',
  'Solo quien es titular del hogar puede pasar la titularidad.':
      'Only the owner of the household can make someone else the owner.',
  'Solo quien es titular del hogar puede quitar a otras personas.':
      'Only the owner of the household can remove other people.',
  'Tu hogar tiene más personas, así que no puedes cambiarte a otro.':
      'There are more people in your household, so you cannot move to another one.',
  'Tu hogar ya tiene datos y se perderían al cambiarte a otro.':
      'Your household already has data, and it would be lost if you moved to another one.',
  'Tu hogar ya tiene datos. Solo se pueden pasar a un hogar vacío.':
      'Your household already has data. It can only be copied to an empty household.',
  'Un pago fijo no se puede convertir en ingreso, ni al revés.':
      'A recurring bill cannot become income, or the other way round.',
  'Un pago fijo se repite cada 1, 2, 3, 6 o 12 meses.':
      'A recurring bill repeats every 1, 2, 3, 6 or 12 months.',
  'El diferido {} no es válido.':
      'The purchase in installments {} is not valid.',
  'El límite por día debe estar entre 1 y {} minutos.':
      'The limit per day must be between 1 and {} minutes.',
  'El límite de hoy es de {} minutos y ya se usó.':
      'The limit for today is {} minutes and it has been used.',
  'La contraseña debe tener al menos {} caracteres.':
      'The password must have at least {} characters.',
  'La fecha en que se hizo no puede ser futura.':
      'The date it was done cannot be in the future.',
  'Ese mantenimiento o vencimiento ya no existe.':
      'That maintenance or expiry date no longer exists.',
  'Otra persona ya lo cambió. Revísalo y vuelve a intentarlo.':
      'Someone else already changed it. Check it and try again.',
  'Se pueden anotar hasta {} mantenimientos y vencimientos.':
      'You can record up to {} maintenance and expiry dates.',
  'El nombre o la nota es muy larga.': 'The name or the note is too long.',
  'El tipo debe ser mantenimiento o vencimiento.':
      'The type must be maintenance or expiry.',
  'Cada cuántos meses se repite no es válido.':
      'The number of months between repeats is not valid.',
  'Los días de anticipación no son válidos.':
      'The days of notice are not valid.',
  'Falta la fecha.': 'The date is missing.',
  'La lista admite hasta {} productos.': 'The list can have up to {} products.',
  'La despensa admite hasta {} productos.': 'The pantry can have up to {} products.',
  'Los minutos de {} no son válidos.': 'The minutes of {} are not valid.',
  'Pide entre 1 y {} movimientos.': 'Ask for between 1 and {} transactions.',
  'Se pueden pasar hasta {} movimientos.':
      'Up to {} transactions can be copied.',
  'Un hogar admite hasta {} hijos o hijas.':
      'A household can have up to {} children.',
  'El movimiento no corresponde a este pago fijo.':
      'The transaction does not match this recurring bill.',
  'Ese movimiento ya paga un pago fijo.':
      'That transaction already pays a recurring bill.',
};
