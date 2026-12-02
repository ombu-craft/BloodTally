local ADDON, KB = ...

-- What's new, as players see it in the game (/btally news). Newest first. Each item
-- has a text per language; a missing language falls back to English.
--
-- Keep items short and player-facing. The full history, with more detail, lives in
-- docs/publishing/CHANGELOG.md (pasted into each CurseForge upload). The window only shows the
-- newest MAX_NEWS versions (UI/Intro.lua), so old entries here can be deleted at any time.

KB.Changelog = {
    {
        version = "0.15.1", date = { 2026, 12, 2 },
        items = {
            { en = "Fixed: the X of the window did nothing while in combat (default theme).",
              es = "Corregido: la X de la ventana no hacía nada en combate (tema por defecto).",
              pt = "Corrigido: o X da janela não fazia nada em combate (tema padrão)." },
        },
    },
    {
        version = "0.15.0", date = { 2026, 12, 2 },
        items = {
            { en = "New Fights tab in the window: every fight in a list, with its result, score, rivals, zone, length and tags. Click one to open its card.",
              es = "Nueva pestaña Peleas en la ventana: todas tus peleas en una lista, con resultado, marcador, rivales, zona, duración y etiquetas. Haz clic en una para abrir su tarjeta.",
              pt = "Nova aba Lutas na janela: todas as suas lutas em uma lista, com resultado, placar, rivais, zona, duração e marcas. Clique em uma para abrir o cartão." },
            { en = "Filter the list by won, lost or drawn, and sort it by any column. /btally fights opens it.",
              es = "Filtra la lista por ganadas, perdidas o empates y ordénala por cualquier columna. /btally fights la abre.",
              pt = "Filtre a lista por vencidas, perdidas ou empates e ordene por qualquer coluna. /btally fights abre a lista." },
        },
    },
    {
        version = "0.14.0", date = { 2026, 12, 1 },
        items = {
            { en = "The fight card has a map: the zone zoomed to the fight, with a numbered point per kill and death and a line joining them in order.",
              es = "La tarjeta de la pelea tiene un mapa: la zona con zoom a la pelea, con un punto numerado por cada kill y muerte y una línea que los une en orden.",
              pt = "O cartão da luta tem um mapa: a zona com zoom na luta, com um ponto numerado para cada kill e morte e uma linha ligando-os em ordem." },
            { en = "Kills and deaths now save where they happened. The map shows for fights recorded from this version on.",
              es = "Las kills y muertes ahora guardan dónde ocurrieron. El mapa aparece en las peleas registradas desde esta versión.",
              pt = "As kills e mortes agora salvam onde aconteceram. O mapa aparece nas lutas registradas a partir desta versão." },
        },
    },
    {
        version = "0.13.3", date = { 2026, 12, 1 },
        items = {
            { en = "Fixed: the vendetta alert never appeared on screen. It now shows, with its sound and voice emote.",
              es = "Corregido: el aviso de vendetta nunca aparecía en pantalla. Ahora se muestra, con su sonido y su emote de voz.",
              pt = "Corrigido: o aviso de vendetta nunca aparecia na tela. Agora aparece, com som e emote de voz." },
            { en = "/btally vendetta log lists the alerts you got, including the warnings from guildmates.",
              es = "/btally vendetta log lista los avisos recibidos, incluidos los de compañeros de hermandad.",
              pt = "/btally vendetta log lista os avisos recebidos, incluindo os de colegas de guilda." },
        },
    },
    {
        version = "0.13.2", date = { 2026, 12, 1 },
        items = {
            { en = "Fights: kills and deaths in a row in the same zone form a fight. A record that was part of one links to its card, with the result, your rivals and tags like Comeback or Revenge.",
              es = "Peleas: las kills y muertes seguidas en la misma zona forman una pelea. Un registro que fue parte de una enlaza a su tarjeta, con el resultado, tus rivales y etiquetas como Comeback o Venganza.",
              pt = "Lutas: kills e mortes seguidas na mesma zona formam uma luta. Um registro que fez parte de uma leva ao seu cartão, com o resultado, seus rivais e marcas como Virada ou Vingança." },
            { en = "The fight card can show its history, and you can remove a rival or a record that was not really part of the fight (nothing is deleted from My records).",
              es = "La tarjeta de la pelea puede mostrar su historial, y puedes quitar un rival o un registro que no era realmente parte de la pelea (no se borra nada de Mis registros).",
              pt = "O cartão da luta pode mostrar o histórico, e você pode remover um rival ou um registro que não fazia parte da luta (nada é apagado de Meus registros)." },
            { en = "Share a fight: post it to the guild chat (it asks first), or take a screenshot of its card. /btally fight opens your latest one.",
              es = "Comparte una pelea: envíala al chat de la hermandad (pregunta antes) o saca una captura de su tarjeta. /btally fight abre la última.",
              pt = "Compartilhe uma luta: envie ao chat da guilda (pergunta antes) ou tire uma captura do cartão. /btally fight abre a mais recente." },
            { en = "A kill counts as a group kill only if a group member was near you: a party in another zone no longer makes it one.",
              es = "Una kill cuenta como de grupo solo si algún miembro estaba cerca tuyo: una party en otra zona ya no la convierte en una.",
              pt = "Uma kill conta como de grupo só se algum membro estava perto de você: uma party em outra zona não a torna mais uma." },
            { en = "The kill detail shows only the members who were near, with a sword on those who had your victim targeted.",
              es = "El detalle de la kill muestra solo a los miembros que estaban cerca, con una espada en los que tenían a tu víctima de objetivo.",
              pt = "O detalhe da kill mostra só os membros que estavam perto, com uma espada nos que tinham a sua vítima como alvo." },
        },
    },
    {
        version = "0.13.1", date = { 2026, 11, 26 },
        items = {
            { en = "Kills made while in a group are marked as \"Group kill\": in a group the game gives the kill to every nearby member, so someone else may have landed it.",
              es = "Las kills hechas en grupo se marcan como \"Kill grupo\": en grupo el juego da la kill a todos los miembros cercanos, así que pudo haberla hecho otro.",
              pt = "As kills feitas em grupo aparecem como \"Kill grupo\": em grupo o jogo dá a kill a todos os membros próximos, então outro pode ter feito." },
            { en = "The detail of a group kill shows your party: class icon, name and level of each member.",
              es = "El detalle de una kill en grupo muestra tu party: ícono de clase, nombre y nivel de cada miembro.",
              pt = "O detalhe de uma kill em grupo mostra a sua party: ícone de classe, nome e nível de cada membro." },
            { en = "The record detail is taller and in two columns, so long lines (like who else hit you) no longer spill out.",
              es = "El detalle de un registro es más alto y en dos columnas, así las líneas largas (como quién más te golpeó) ya no se salen.",
              pt = "O detalhe de um registro é mais alto e em duas colunas, assim as linhas longas (como quem mais atacou você) não saem mais do quadro." },
        },
    },
    {
        version = "0.13.0", date = { 2026, 11, 26 },
        items = {
            { en = "Redesigned welcome window, with a quick setup for language, theme, sharing, the minimap button and alerts.",
              es = "Ventana de bienvenida rediseñada, con una configuración rápida de idioma, tema, compartir, botón del minimapa y alertas.",
              pt = "Janela de boas-vindas redesenhada, com uma configuração rápida de idioma, tema, compartilhamento, botão do minimapa e alertas." },
            { en = "This What's new tab, next to the welcome: /btally news, or the button in Settings.",
              es = "Esta pestaña de novedades, junto a la bienvenida: /btally news, o el botón en Ajustes.",
              pt = "Esta aba de novidades, ao lado das boas-vindas: /btally news, ou o botão em Ajustes." },
            { en = "BloodTally now has its own page in the game's Options > AddOns.",
              es = "BloodTally ahora tiene su propia página en Opciones > AddOns del juego.",
              pt = "O BloodTally agora tem sua própria página em Opções > AddOns do jogo." },
            { en = "After an update, a line in chat tells you the new version.",
              es = "Después de una actualización, una línea en el chat te avisa la nueva versión.",
              pt = "Depois de uma atualização, uma linha no chat avisa a nova versão." },
        },
    },
    {
        version = "0.12.1", date = { 2026, 11, 23 },
        items = {
            { en = "Fixed a leaderboard entry that could get stuck after a member reinstalled the addon.",
              es = "Corregida una entrada de la clasificación que podía quedar trabada si un miembro reinstalaba el addon.",
              pt = "Corrigida uma entrada da classificação que podia ficar travada se um membro reinstalasse o addon." },
            { en = "My Records shows your own level in each fight (column and detail).",
              es = "Mis registros muestra tu propio nivel en cada pelea (columna y detalle).",
              pt = "Meus registros mostra o seu próprio nível em cada luta (coluna e detalhe)." },
            { en = "A welcome window the first time the addon runs.",
              es = "Una ventana de bienvenida la primera vez que se ejecuta el addon.",
              pt = "Uma janela de boas-vindas na primeira vez que o addon roda." },
        },
    },
    {
        version = "0.12.0", date = { 2026, 11, 22 },
        items = {
            { en = "The leaderboard is now per guild: only kills made while in it count.",
              es = "La clasificación ahora es por hermandad: solo cuentan las kills hechas estando en ella.",
              pt = "A classificação agora é por guilda: só contam as kills feitas enquanto estava nela." },
            { en = "Kills and deaths from before you installed the addon count in your personal totals.",
              es = "Las kills y muertes de antes de instalar el addon cuentan en tus totales personales.",
              pt = "As kills e mortes de antes de instalar o addon contam nos seus totais pessoais." },
            { en = "The record detail shows the guild you were in at the time.",
              es = "El detalle de un registro muestra la hermandad en la que estabas en ese momento.",
              pt = "O detalhe de um registro mostra a guilda em que você estava naquele momento." },
        },
    },
}
